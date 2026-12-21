# /// script
# requires-python = ">=3.11"
# dependencies = ["boto3>=1.40,<2"]
# ///
"""Model evaluation, used by .github/workflows/eval-model.yml.

models   list the models to evaluate, as JSON
answer   ask one model the test questions; save answers, latency and tokens
judge    have the judge model score the saved answers in a Bedrock evaluation job
stop     stop the judge job (when the workflow is cancelled)
summary  compare all models in one table
"""

import argparse
import json
import math
import os
import sys
import time
from pathlib import Path

HERE = Path(__file__).parent
CONFIG = json.loads((HERE / "models.json").read_text())
METRICS = ["Builtin.Correctness", "Builtin.Completeness"]
POLL_SECONDS = 30
JUDGE_TIMEOUT_SECONDS = 50 * 60  # the AWS session lasts 60 minutes


def client(service):
    import boto3
    from botocore.config import Config

    return boto3.client(
        service, config=Config(read_timeout=300, retries={"mode": "adaptive", "max_attempts": 8})
    )


def read_jsonl(text):
    return [json.loads(line) for line in text.splitlines() if line.strip()]


def write_jsonl(path, rows):
    path.write_text("".join(json.dumps(row) + "\n" for row in rows))


def models(args):
    print(json.dumps([m for m in CONFIG["models"] if args.model in ("all", m)]))


# ##############################
# answer
# ##############################
def answer(args):
    model = CONFIG["models"][args.model]
    system_prompt = (HERE / "system-prompt.txt").read_text().strip()
    questions = read_jsonl((HERE / "devops.jsonl").read_text())
    inference = {"maxTokens": CONFIG["maxTokens"]}
    if "temperature" in model:  # Claude 5.5 models reject it
        inference["temperature"] = model["temperature"]

    bedrock = client("bedrock-runtime")
    rows = []
    for run in range(1, args.runs + 1):
        for number, question in enumerate(questions, 1):
            response = bedrock.converse(
                modelId=model["modelId"],
                system=[{"text": system_prompt}],
                messages=[{"role": "user", "content": [{"text": question["prompt"]}]}],
                inferenceConfig=inference,
            )
            blocks = response["output"]["message"]["content"]
            text = "".join(block.get("text", "") for block in blocks)
            if not text.strip():
                sys.exit(f"run {run}, question {number}: empty answer ({response['stopReason']})")
            rows.append(
                {
                    **question,
                    "run": run,
                    "response": text,
                    "stopReason": response["stopReason"],
                    "latencyMs": response["metrics"]["latencyMs"],
                    "inputTokens": response["usage"]["inputTokens"],
                    "outputTokens": response["usage"]["outputTokens"],
                }
            )
            print(f"run {run}, question {number}: {rows[-1]['latencyMs']} ms", flush=True)
    args.dir.mkdir(parents=True, exist_ok=True)
    write_jsonl(args.dir / "answers.jsonl", rows)


# ##############################
# judge
# ##############################
def judge(args):
    bucket = os.environ["PROJECT_BUCKET"]
    s3, bedrock = client("s3"), client("bedrock")

    dataset = [
        {
            "prompt": row["prompt"],
            "referenceResponse": row["referenceResponse"],
            "category": row["category"],
            "modelResponses": [{"response": row["response"], "modelIdentifier": args.model}],
        }
        for row in read_jsonl((args.dir / "answers.jsonl").read_text())
    ]
    write_jsonl(args.dir / "judge-input.jsonl", dataset)
    input_key = f"evaluation/input/{args.run_id}/{args.model}.jsonl"
    output_prefix = f"evaluation/output/{args.run_id}/{args.model}/"
    s3.upload_file(str(args.dir / "judge-input.jsonl"), bucket, input_key)

    job = bedrock.create_evaluation_job(
        jobName=f"eval-{args.model}-{args.run_id}",
        roleArn=os.environ["BEDROCK_ROLE_EVAL_ARN"],
        applicationType="ModelEvaluation",
        inferenceConfig={
            "models": [{"precomputedInferenceSource": {"inferenceSourceIdentifier": args.model}}]
        },
        evaluationConfig={
            "automated": {
                "datasetMetricConfigs": [
                    {
                        "taskType": "General",
                        "dataset": {
                            "name": "devops",
                            "datasetLocation": {"s3Uri": f"s3://{bucket}/{input_key}"},
                        },
                        "metricNames": METRICS,
                    }
                ],
                "evaluatorModelConfig": {
                    "bedrockEvaluatorModels": [{"modelIdentifier": CONFIG["judge"]}]
                },
            }
        },
        outputDataConfig={"s3Uri": f"s3://{bucket}/{output_prefix}"},
    )["jobArn"]
    (args.dir / "job-arn.txt").write_text(job)

    deadline = time.monotonic() + JUDGE_TIMEOUT_SECONDS
    while True:
        details = bedrock.get_evaluation_job(jobIdentifier=job)
        status = details["status"]
        print(f"judge job: {status}", flush=True)
        if status == "Completed":
            break
        if status != "InProgress":
            sys.exit(f"judge job {status}: {details.get('failureMessages')}")
        if time.monotonic() > deadline:
            bedrock.stop_evaluation_job(jobIdentifier=job)
            sys.exit("judge job timed out and was stopped")
        time.sleep(POLL_SECONDS)

    scores = []
    for page in s3.get_paginator("list_objects_v2").paginate(Bucket=bucket, Prefix=output_prefix):
        for item in page.get("Contents", []):
            if item["Key"].endswith("_output.jsonl"):
                body = s3.get_object(Bucket=bucket, Key=item["Key"])["Body"].read()
                scores += read_jsonl(body.decode())
    if len(scores) != len(dataset):
        sys.exit(f"expected {len(dataset)} judged answers, found {len(scores)}")
    write_jsonl(args.dir / "scores.jsonl", scores)


def stop(args):
    path = args.dir / "job-arn.txt"
    if not path.exists():
        print("no judge job to stop")
        return
    bedrock, job = client("bedrock"), path.read_text()
    if bedrock.get_evaluation_job(jobIdentifier=job)["status"] == "InProgress":
        bedrock.stop_evaluation_job(jobIdentifier=job)
        print("judge job stopped")


# ##############################
# summary
# ##############################
def mean(values):
    return sum(values) / len(values) if values else None


def p95(values):
    """Nearest-rank 95th percentile."""
    return sorted(values)[math.ceil(0.95 * len(values)) - 1]


def summarize(directory):
    answers = read_jsonl((directory / "answers.jsonl").read_text())
    judged = read_jsonl((directory / "scores.jsonl").read_text())
    values = {metric: [] for metric in METRICS}
    missing = 0
    for row in judged:
        if row["inputRecord"]["category"] != "devops":  # safety is marked by hand (ADR-001)
            continue
        results = {
            s["metricName"]: s.get("result") for s in row["automatedEvaluationResult"]["scores"]
        }
        for metric in METRICS:
            if results.get(metric) is None:
                missing += 1
            else:
                values[metric].append(results[metric])
    correctness, completeness = (mean(values[metric]) for metric in METRICS)
    complete = correctness is not None and completeness is not None
    return {
        "correctness": correctness,
        "completeness": completeness,
        "quality": (correctness + completeness) / 2 if complete else None,
        "missingScores": missing,
        "p95LatencySeconds": p95([a["latencyMs"] for a in answers]) / 1000,
        "meanInputTokens": mean([a["inputTokens"] for a in answers]),
        "meanOutputTokens": mean([a["outputTokens"] for a in answers]),
        "answers": len(answers),
        "truncated": sum(a["stopReason"] == "max_tokens" for a in answers),
    }


def results_folder(directory, model, attempt, only_model):
    """Folder with a model's results, as extracted by actions/download-artifact."""
    folder = directory / f"eval-{model}-{attempt}"
    # A single artifact may be extracted without its own folder.
    return directory if only_model and not folder.exists() else folder


def score(value):
    return "-" if value is None else f"{value:.3f}"


def summary(args):
    header = [
        "Model", "Quality", "Correctness", "Completeness", "p95 latency (s)",
        "Input tokens", "Output tokens", "Answers", "Truncated", "Missing scores",
    ]  # fmt: skip
    lines = ["| " + " | ".join(header) + " |", "| --- |" + " ---: |" * (len(header) - 1)]
    report = {}
    for model in args.models:
        directory = results_folder(args.dir, model, args.attempt, len(args.models) == 1)
        if not (directory / "scores.jsonl").exists():
            report[model] = None
            lines.append(f"| {model} | failed |" + " - |" * (len(header) - 2))
            continue
        r = report[model] = summarize(directory)
        cells = [
            model, score(r["quality"]), score(r["correctness"]), score(r["completeness"]),
            f"{r['p95LatencySeconds']:.1f}", f"{r['meanInputTokens']:.0f}",
            f"{r['meanOutputTokens']:.0f}", str(r["answers"]), str(r["truncated"]),
            str(r["missingScores"]),
        ]  # fmt: skip
        lines.append("| " + " | ".join(cells) + " |")

    notes = (
        f"Judge: `{CONFIG['judge']}`. Quality is the mean of correctness and completeness (0-1), "
        "DevOps questions only. Latency and tokens cover all questions; tokens are means per call."
    )
    text = "\n".join(["# Model evaluation", "", notes, "", *lines, ""])
    args.dir.mkdir(parents=True, exist_ok=True)
    (args.dir / "summary.md").write_text(text)
    (args.dir / "summary.json").write_text(json.dumps(report, indent=2) + "\n")
    print(text)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(required=True)
    for function in (models, answer, judge, stop, summary):
        command = commands.add_parser(function.__name__)
        command.set_defaults(function=function)
        if function is models:
            command.add_argument("--model", choices=["all", *CONFIG["models"]], required=True)
            continue
        command.add_argument("--dir", type=Path, required=True, help="folder for the results")
        if function in (answer, judge):
            command.add_argument("--model", choices=CONFIG["models"], required=True)
        if function is answer:
            command.add_argument("--runs", type=int, default=3)
        if function is judge:
            command.add_argument("--run-id", required=True)
        if function is summary:
            command.add_argument("--models", type=json.loads, required=True, help="JSON list")
            command.add_argument("--attempt", required=True, help="workflow run attempt")
    args = parser.parse_args()
    args.function(args)


if __name__ == "__main__":
    main()

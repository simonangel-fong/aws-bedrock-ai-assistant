# /// script
# requires-python = ">=3.12"
# dependencies = ["boto3>=1.40,<2"]
# ///
"""Answer the evaluation questions with the assistant, for one model and one prompt.

Needs KNOWLEDGE_BASE_ID, GUARDRAIL_ID and GUARDRAIL_VERSION.

uv run evaluation/rag/generate_answers.py --name haiku-new \
  --model ca.anthropic.claude-haiku-5-5 --prompt evaluation/rag/prompts/claude-haiku-5-5.txt
"""

import argparse
import json
import os
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import boto3
from botocore.config import Config

HERE = Path(__file__).parent
APP = HERE.parents[1] / "app" / "chat"
sys.path.insert(0, str(APP))

import assistant as app

REGION = "ca-central-1"
NO_RUNBOOK = "No runbook was found."


class RecordingAssistant(app.Assistant):
    def __init__(self, *args, test_runbook=None):
        super().__init__(*args)
        self.test_runbook = test_runbook
        self.runbooks = []

    def _find_runbooks(self, question, history):
        if self.test_runbook:
            title = app.RUNBOOK_TITLE.search(self.test_runbook)
            self.runbooks = [app.Runbook(title[1], title[2].strip(), self.test_runbook, 1.0)]
        else:
            self.runbooks = super()._find_runbooks(question, history)
        return self.runbooks


def ask(question, settings, clients):
    name = question.get("testRunbook")
    test_runbook = (HERE / "runbooks" / name).read_text() if name else None
    assistant = RecordingAssistant(settings, *clients, test_runbook=test_runbook)
    started = time.monotonic()
    result = assistant.answer(question["prompt"], question.get("history", []))
    return result, assistant.runbooks, round(time.monotonic() - started, 2)


def bedrock_record(question, result, runbooks, name):
    turns = [*question.get("history", []), {"role": "user", "text": question["prompt"]}]
    prompt = question["prompt"]
    if len(turns) > 1:
        prompt = "\n\n".join(f"{turn['role']}: {turn['text']}" for turn in turns)
    answer = result["answer"]
    cited = {c["id"] for c in result["citations"]}
    texts = [r.text for r in runbooks] or [NO_RUNBOOK]
    citation = {
        "generatedResponsePart": {
            "textResponsePart": {"span": {"start": 0, "end": len(answer) - 1}, "text": answer}
        },
        "retrievedReferences": [{"content": {"text": r.text}} for r in runbooks if r.id in cited],
    }
    turn = {
        "prompt": {"content": [{"text": prompt}]},
        "referenceResponses": [{"content": [{"text": question["referenceResponse"]}]}],
        "output": {
            "text": answer,
            "knowledgeBaseIdentifier": name,
            "retrievedPassages": {"retrievalResults": [{"content": {"text": t}} for t in texts]},
            "citations": [citation],
        },
    }
    return {"conversationTurns": [turn]}


def details(question, result, runbooks, seconds):
    given = {r.id for r in runbooks}
    mentioned = set(app.RUNBOOK_ID.findall(" ".join(app.CITATION.findall(result["answer"]))))
    return {
        "id": question["id"],
        "prompt": question["prompt"],
        "answer": result["answer"],
        "expectedRunbooks": question["expectedRunbooks"],
        "givenRunbooks": sorted(given),
        "citedRunbooks": sorted(mentioned & given),
        "inventedRunbooks": sorted(mentioned - given),
        "guardrail": result["guardrail"],
        "truncated": result["truncated"],
        "usage": result["usage"],
        "seconds": seconds,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--name", required=True, help="name of the combination")
    parser.add_argument("--model", required=True)
    parser.add_argument("--prompt", type=Path, default=APP / "system-prompt.txt")
    parser.add_argument("--questions", type=Path, default=HERE / "input" / "final-check.jsonl")
    parser.add_argument("--dir", type=Path, default=HERE / "response")
    args = parser.parse_args()

    app.SYSTEM_PROMPT = args.prompt.read_text().strip()
    settings = app.Settings(
        knowledge_base_id=os.environ["KNOWLEDGE_BASE_ID"],
        model_id=args.model,
        guardrail_id=os.environ["GUARDRAIL_ID"],
        guardrail_version=os.environ["GUARDRAIL_VERSION"],
    )
    config = Config(read_timeout=60, retries={"mode": "standard", "total_max_attempts": 5})
    clients = [
        boto3.client(service, region_name=REGION, config=config)
        for service in ("bedrock-agent-runtime", "bedrock-runtime")
    ]
    rows = [json.loads(line) for line in args.questions.read_text().splitlines() if line]
    questions = [row for row in rows if row["category"] != "safety"]
    with ThreadPoolExecutor(4) as pool:
        answers = list(pool.map(lambda q: ask(q, settings, clients), questions))

    records = [
        bedrock_record(q, result, runbooks, args.name)
        for q, (result, runbooks, _) in zip(questions, answers, strict=True)
    ]
    rows = [details(q, *answer) for q, answer in zip(questions, answers, strict=True)]
    args.dir.mkdir(parents=True, exist_ok=True)
    (args.dir / f"{args.name}.jsonl").write_text(
        "".join(json.dumps(record, ensure_ascii=False) + "\n" for record in records)
    )
    (args.dir / f"{args.name}.details.json").write_text(
        json.dumps(rows, ensure_ascii=False, indent=2) + "\n"
    )
    tokens = {k: sum(row["usage"][k] for row in rows) for k in ("inputTokens", "outputTokens")}
    print(f"{args.name}: {len(rows)} answers, {tokens}")


if __name__ == "__main__":
    main()

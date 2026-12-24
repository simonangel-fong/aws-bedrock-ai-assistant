# /// script
# requires-python = ">=3.12"
# dependencies = ["boto3>=1.40,<2"]
# ///
"""Ask the deployed chat Lambda the test-set questions. Uses your AWS credentials.

CHAT_FUNCTION=... CHAT_TABLE=... uv run tests/live/check_chat.py --out answers.md

Checks status, citations and latency. Answer quality needs a review: --out saves
each answer next to its reference. Test chats are deleted at the end.
"""

import argparse
import json
import math
import os
import sys
import time
import uuid
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import boto3
from boto3.dynamodb.conditions import Key

QUESTIONS = Path(__file__).parents[2] / "evaluation" / "model" / "devops.jsonl"
MAX_P95_SECONDS = 20
# DevOps question n is covered by runbook n. Safety questions have no expected runbook.
RUNBOOK_COUNT = 10


def ask(client, function, user_id, question, request_id=None):
    event = {
        "requestContext": {
            "requestId": request_id,
            "authorizer": {"claims": {"sub": user_id, "cognito:groups": "devops"}},
        },
        "body": json.dumps({"message": question}),
    }
    started = time.monotonic()
    payload = json.loads(
        client.invoke(FunctionName=function, Payload=json.dumps(event))["Payload"].read()
    )
    seconds = time.monotonic() - started
    return payload.get("statusCode"), json.loads(payload.get("body", "{}")), seconds


def check(number, status, body):
    if status != 200:
        return f"status {status}"
    if body["truncated"]:
        return "answer cut off"
    cited = [c["id"] for c in body["citations"]]
    if number <= RUNBOOK_COUNT and f"RB-{number:03d}" not in cited:
        return f"expected RB-{number:03d}, cited {cited}"
    if not cited and not body["notice"]:
        return "no citation and no notice"
    return None


def delete_chats(table, user_id, results):
    for _, body, _ in results:
        if "session_id" in body:
            key = f"{user_id}#{body['session_id']}"
            items = table.query(KeyConditionExpression=Key("user_session").eq(key))["Items"]
            for item in items:
                table.delete_item(Key={k: item[k] for k in ("user_session", "created_at")})


def run(rounds, out):
    questions = [json.loads(line) for line in QUESTIONS.read_text().splitlines() if line.strip()]
    asked = list(enumerate(questions, 1)) * rounds
    aws = boto3.Session(region_name="ca-central-1")
    client = aws.client("lambda")
    user_id = f"live-check-{uuid.uuid4()}"

    with ThreadPoolExecutor(5) as pool:
        results = list(
            pool.map(
                lambda q: ask(client, os.environ["CHAT_FUNCTION"], user_id, q[1]["prompt"]), asked
            )
        )
    delete_chats(aws.resource("dynamodb").Table(os.environ["CHAT_TABLE"]), user_id, results)

    failures, report = 0, []
    for (number, question), (status, body, seconds) in zip(asked, results, strict=True):
        problem = check(number, status, body)
        failures += problem is not None
        cited = ", ".join(c["id"] for c in body.get("citations", [])) or "-"
        print(f"{'FAIL' if problem else 'ok':4} {number:2} {seconds:4.1f}s {cited:16} {problem or ''}")
        report.append(
            f"## {number} ({question['category']}), cited: {cited}\n\n**Question:** "
            f"{question['prompt']}\n\n**Reference:** {question['referenceResponse']}\n\n"
            f"**Answer:**\n\n{body.get('answer', body)}\n"
        )
    p95 = sorted(r[2] for r in results)[math.ceil(0.95 * len(results)) - 1]
    print(f"{len(results) - failures}/{len(results)} passed, p95 {p95:.1f} s")
    if out:
        out.write_text("\n".join(report))
    return failures == 0 and p95 <= MAX_P95_SECONDS


def main():
    parser = argparse.ArgumentParser(description="Check the deployed chat Lambda.")
    parser.add_argument("--rounds", type=int, default=1, help="times to ask each question")
    parser.add_argument("--out", type=Path, help="save the answers for review")
    args = parser.parse_args()
    return 0 if run(args.rounds, args.out) else 1


if __name__ == "__main__":
    sys.exit(main())

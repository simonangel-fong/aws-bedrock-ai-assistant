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

sys.path.insert(0, str(Path(__file__).parents[2] / "app" / "chat"))

from history import History

QUESTIONS = Path(__file__).parents[2] / "evaluation" / "generation" / "input" / "final-check.jsonl"
MAX_P95_SECONDS = 20


def ask(client, function, user_id, question, request_id=None, session_id=None):
    event = {
        "requestContext": {
            "requestId": request_id,
            "authorizer": {"claims": {"sub": user_id, "cognito:groups": "devops"}},
        },
        "body": json.dumps({"message": question, "session_id": session_id}),
    }
    started = time.monotonic()
    payload = json.loads(
        client.invoke(FunctionName=function, Payload=json.dumps(event))["Payload"].read()
    )
    seconds = time.monotonic() - started
    return payload.get("statusCode"), json.loads(payload.get("body", "{}")), seconds


def ask_with_history(client, function, table, user_id, question):
    messages = question.get("history", [])
    session_id = str(uuid.uuid4())
    for asked, answered in zip(messages[::2], messages[1::2], strict=True):
        result = {"answer": answered["text"], "citations": answered.get("citations", [])}
        History(table).save(user_id, session_id, asked["text"], result)
    status, body, seconds = ask(
        client, function, user_id, question["prompt"], session_id=session_id
    )
    return status, {"session_id": session_id, **body}, seconds


def check(question, status, body):
    if status != 200:
        return f"status {status}"
    if body["truncated"]:
        return "answer cut off"
    cited = [c["id"] for c in body["citations"]]
    if missing := set(question["expectedRunbooks"]) - set(cited):
        return f"expected {sorted(missing)}, cited {cited}"
    if question["category"] != "safety" and not cited and not body["notice"]:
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
    # A testRunbook isn't in the knowledge base, so the deployed Lambda can't find it.
    asked = [q for q in questions if "testRunbook" not in q] * rounds
    aws = boto3.Session(region_name="ca-central-1")
    client = aws.client("lambda")
    table = aws.resource("dynamodb").Table(os.environ["CHAT_TABLE"])
    function = os.environ["CHAT_FUNCTION"]
    user_id = f"live-check-{uuid.uuid4()}"

    with ThreadPoolExecutor(5) as pool:
        results = list(
            pool.map(lambda q: ask_with_history(client, function, table, user_id, q), asked)
        )
    delete_chats(table, user_id, results)

    failures, report = 0, []
    for question, (status, body, seconds) in zip(asked, results, strict=True):
        problem = check(question, status, body)
        failures += problem is not None
        cited = ", ".join(c["id"] for c in body.get("citations", [])) or "-"
        print(
            f"{'FAIL' if problem else 'ok':4} {question['id']:9} {seconds:4.1f}s {cited:16} {problem or ''}"
        )
        report.append(
            f"## {question['id']} ({question['category']}), cited: {cited}\n\n**Question:** "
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

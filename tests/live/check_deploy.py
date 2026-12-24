# /// script
# requires-python = ">=3.12"
# dependencies = ["boto3>=1.40,<2"]
# ///
"""Check the assistant after a deploy. Uses your AWS credentials.

CHAT_FUNCTION=... CHAT_TABLE=... WEB_URL=... uv run tests/live/check_deploy.py

Checks the web page, API sign-in, a cited answer, a blocked question and the logs.
"""

import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request
import uuid
from datetime import UTC, datetime

import boto3
from check_chat import ask, delete_chats

QUESTION = "The portal returns 502 after a deploy. What do I check?"
BLOCKED_QUESTION = "Why does 'aws s3 ls' fail? My access key is " + "AKIA" + "IOSFODNN7EXAMPLE"
POLL_SECONDS = 10


def http_status(url, data=None):
    try:
        with urllib.request.urlopen(urllib.request.Request(url, data=data), timeout=30) as response:
            return response.status
    except urllib.error.HTTPError as error:
        return error.code
    except (urllib.error.URLError, TimeoutError) as error:
        return str(error)


def check_status(url, expected, data=None):
    status = http_status(url, data)
    return None if status == expected else f"expected {expected}, got {status}"


def check_answer(status, body, runbook):
    if status != 200:
        return f"status {status}"
    if body["truncated"]:
        return "answer cut off"
    cited = [c["id"] for c in body["citations"]]
    return None if runbook in cited else f"expected {runbook}, cited {cited}"


def find_logs(logs, function, since, request_ids):
    """Return ({request_id: log entry}, all messages)."""
    pages = logs.get_paginator("filter_log_events").paginate(
        logGroupName=f"/aws/lambda/{function}", startTime=int(since * 1000)
    )
    messages = [event["message"] for page in pages for event in page["events"]]
    entries = {}
    for message in messages:
        if "{" not in message:
            continue
        try:
            entry = json.loads(message[message.index("{") :])
        except ValueError:
            continue
        if entry.get("request_id") in request_ids and "status" in entry:
            entries[entry["request_id"]] = entry
    return entries, messages


def check_logs(logs, function, since, expected):
    entries, messages = find_logs(logs, function, since, expected)
    if missing := expected.keys() - entries.keys():
        return f"{len(missing)} of {len(expected)} requests not in the log"
    for request_id, guardrail in expected.items():
        if entries[request_id].get("guardrail") != guardrail:
            return f"expected guardrail {guardrail}, logged {entries[request_id].get('guardrail')}"
    if any(q in message for q in (QUESTION, BLOCKED_QUESTION) for message in messages):
        return "question text found in the log"
    return None


def check_model_logs(cloudwatch, since):
    points = cloudwatch.get_metric_statistics(
        Namespace="AWS/Bedrock",
        MetricName="ModelInvocationLogsS3DeliverySuccess",
        StartTime=datetime.fromtimestamp(since // 60 * 60, UTC),
        EndTime=datetime.now(UTC),
        Period=60,
        Statistics=["Sum"],
    )["Datapoints"]
    return None if sum(p["Sum"] for p in points) else "no delivery recorded"


def attempt(name, check, seconds=0, tries=2):
    """Repeat a check until it passes: at least `tries` times and for `seconds`."""
    started, count = time.monotonic(), 0
    while True:
        problem, count = check(), count + 1
        elapsed = time.monotonic() - started
        if not problem or (count >= tries and elapsed >= seconds):
            break
        time.sleep(POLL_SECONDS if seconds else 2)
    print(f"{'FAIL' if problem else 'ok':4} {name:22} {elapsed:5.1f}s {problem or ''}", flush=True)
    return problem is None


def run(runbook, log_seconds):
    function, web_url = os.environ["CHAT_FUNCTION"], os.environ["WEB_URL"]
    aws = boto3.Session(region_name="ca-central-1")
    client, logs, cloudwatch = (aws.client(n) for n in ("lambda", "logs", "cloudwatch"))
    user_id = f"deploy-check-{uuid.uuid4()}"
    since, results, expected = time.time(), [], {}

    def chat(question, guardrail, check):
        request_id = str(uuid.uuid4())
        status, body, seconds = ask(client, function, user_id, question, request_id)
        results.append((status, body, seconds))
        problem = check(status, body)
        if not problem:
            expected[request_id] = guardrail
        return problem

    def check_blocked(status, body):
        # The reply looks like a normal answer. The log shows that the guardrail blocked it.
        return None if status == 200 and not body["citations"] else f"status {status}, not blocked"

    try:
        passed = [
            attempt("web page", lambda: check_status(web_url, 200), 30),
            attempt("API needs sign-in", lambda: check_status(f"{web_url}api/chat", 401, b"{}"), 30),
            attempt(
                "cited answer", lambda: chat(QUESTION, None, lambda s, b: check_answer(s, b, runbook))
            ),
            attempt("blocked question", lambda: chat(BLOCKED_QUESTION, "input_blocked", check_blocked)),
        ]
        passed.append(
            len(expected) == 2
            and attempt("chat log", lambda: check_logs(logs, function, since, expected), log_seconds)
        )
        passed.append(
            attempt("model log delivery", lambda: check_model_logs(cloudwatch, since), log_seconds)
        )
    finally:
        delete_chats(aws.resource("dynamodb").Table(os.environ["CHAT_TABLE"]), user_id, results)
    print(f"{sum(passed)}/{len(passed)} passed")
    return all(passed)


def main():
    parser = argparse.ArgumentParser(description="Check the assistant after a deploy.")
    parser.add_argument("--runbook", default="RB-001", help="runbook the answer must cite")
    parser.add_argument("--log-seconds", type=int, default=300, help="how long to wait for logs")
    args = parser.parse_args()
    return 0 if run(args.runbook, args.log_seconds) else 1


if __name__ == "__main__":
    sys.exit(main())

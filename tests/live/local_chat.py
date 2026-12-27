# /// script
# requires-python = ">=3.12"
# dependencies = ["boto3>=1.40,<2"]
# ///
"""Ask the assistant from the command line, for local testing.

KNOWLEDGE_BASE_ID=... uv run tests/live/local_chat.py "The portal returns 502 after a deploy"

With --session, the chat is saved, and follow-up questions work (needs CHAT_TABLE):

KNOWLEDGE_BASE_ID=... CHAT_TABLE=... uv run tests/live/local_chat.py --session demo "What next?"
"""

import argparse
import json
import os
import sys
from pathlib import Path

import boto3

sys.path.insert(0, str(Path(__file__).parents[2] / "app" / "chat"))

from assistant import Assistant, Settings
from history import History

LOCAL_USER = "local-test"


def main():
    parser = argparse.ArgumentParser(description="Ask the DevOps assistant a question.")
    parser.add_argument("question")
    parser.add_argument("--session", help="session name, to keep the chat history")
    args = parser.parse_args()

    aws = boto3.Session(region_name="ca-central-1")
    assistant = Assistant(
        Settings(knowledge_base_id=os.environ["KNOWLEDGE_BASE_ID"]),
        retriever=aws.client("bedrock-agent-runtime"),
        model=aws.client("bedrock-runtime"),
    )
    if args.session:
        history = History(aws.resource("dynamodb").Table(os.environ["CHAT_TABLE"]))
        result = assistant.answer(args.question, history.load(LOCAL_USER, args.session))
        history.save(LOCAL_USER, args.session, args.question, result)
    else:
        result = assistant.answer(args.question)
    print(result.pop("answer"), "\n")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()

"""Chat history in DynamoDB. One item per exchange: a question and its answer."""

import time
from datetime import UTC, datetime

from boto3.dynamodb.conditions import Attr, Key

RETENTION_SECONDS = 60 * 24 * 3600
MAX_EXCHANGES = 5  # sent to the model with each question


class History:
    def __init__(self, table):
        """table: boto3 DynamoDB Table resource."""
        self.table = table

    def load(self, user_id, session_id):
        """Latest messages, oldest first, in the format used by Assistant.answer."""
        response = self.table.query(
            KeyConditionExpression=Key("user_session").eq(_key(user_id, session_id)),
            # DynamoDB can take days to delete expired items.
            FilterExpression=Attr("expires_at").gt(int(time.time())),
            ScanIndexForward=False,
            Limit=MAX_EXCHANGES,
            ConsistentRead=True,
        )
        messages = []
        for item in reversed(response["Items"]):
            messages.append({"role": "user", "text": item["question"]})
            messages.append(
                {"role": "assistant", "text": item["answer"], "citations": item["citations"]}
            )
        return messages

    def save(self, user_id, session_id, question, result):
        """result: the return value of Assistant.answer."""
        now = datetime.now(UTC)
        self.table.put_item(
            Item={
                "user_session": _key(user_id, session_id),
                "created_at": now.isoformat(timespec="microseconds"),
                "question": question,
                "answer": result["answer"],
                "citations": result["citations"],
                "expires_at": int(now.timestamp()) + RETENTION_SECONDS,
            }
        )


def _key(user_id, session_id):
    # The user is part of the key, so a session ID alone can't open another user's chat.
    if not user_id or not session_id or "#" in user_id or "#" in session_id:
        raise ValueError("invalid user or session ID")
    return f"{user_id}#{session_id}"

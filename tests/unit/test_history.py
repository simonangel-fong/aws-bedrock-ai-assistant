import sys
import time
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).parents[2] / "app" / "chat"))

from history import MAX_EXCHANGES, RETENTION_SECONDS, History

RESULT = {"answer": "A", "citations": [{"id": "RB-001", "title": "T"}], "notice": None}


class FakeTable:
    def __init__(self, items=()):
        self.items = list(items)

    def put_item(self, Item):
        self.items.append(Item)

    def query(self, **request):
        self.request = request
        return {"Items": self.items}


def test_load_returns_messages_oldest_first():
    newest_first = [
        {"question": "Q2", "answer": "A2", "citations": []},
        {"question": "Q1", "answer": "A1", "citations": RESULT["citations"]},
    ]
    table = FakeTable(newest_first)
    messages = History(table).load("user", "session")
    assert [m["text"] for m in messages] == ["Q1", "A1", "Q2", "A2"]
    assert [m["role"] for m in messages] == ["user", "assistant"] * 2
    assert messages[1]["citations"] == RESULT["citations"]
    assert table.request["Limit"] == MAX_EXCHANGES
    assert table.request["ScanIndexForward"] is False


def test_save_keys_by_user_and_expires_after_90_days():
    table = FakeTable()
    History(table).save("user", "session", "Q", RESULT)
    item = table.items[0]
    assert item["user_session"] == "user#session"
    assert (item["question"], item["answer"]) == ("Q", "A")
    assert abs(item["expires_at"] - time.time() - RETENTION_SECONDS) < 5
    assert RETENTION_SECONDS == 90 * 86400


@pytest.mark.parametrize("ids", [("", "s"), ("u", ""), ("u#x", "s"), ("u", "x#s")])
def test_ambiguous_ids_are_refused(ids):
    with pytest.raises(ValueError):
        History(FakeTable()).load(*ids)

import base64
import json
import logging
import sys
import uuid
from pathlib import Path

import pytest
from botocore.exceptions import ClientError, ReadTimeoutError

sys.path.insert(0, str(Path(__file__).parents[2] / "app" / "chat"))

import handler

SESSION = str(uuid.uuid4())
SECRET = "secret-question-text"
RESULT = {
    "answer": "secret-answer-text [RB-001]",
    "citations": [{"id": "RB-001", "title": "T"}],
    "runbooks_found": 1,
    "notice": None,
    "truncated": False,
    "usage": {"inputTokens": 1, "outputTokens": 2},
    "guardrail": None,
}


class FakeAssistant:
    error = None
    result = RESULT

    def answer(self, question, history, metadata):
        self.question, self.history, self.metadata = question, history, metadata
        if self.error:
            raise self.error
        return self.result


class FakeHistory:
    save_error = None

    def __init__(self):
        self.loaded, self.saved = [], []

    def load(self, user_id, session_id):
        self.loaded.append((user_id, session_id))
        return []

    def save(self, *args):
        if self.save_error:
            raise self.save_error
        self.saved.append(args)


@pytest.fixture
def fakes(monkeypatch):
    pair = FakeAssistant(), FakeHistory()
    monkeypatch.setattr(handler, "services", lambda: pair)
    return pair


def call(body=None, groups="devops", sub="user-1", **event):
    claims = {k: v for k, v in {"sub": sub, "cognito:groups": groups}.items() if v}
    body = {"message": SECRET} if body is None else body
    event = {
        "requestContext": {"requestId": "r1", "authorizer": {"claims": claims}},
        "body": body if isinstance(body, str) else json.dumps(body),
        **event,
    }
    response = handler.lambda_handler(event, None)
    return response["statusCode"], json.loads(response["body"]), response["headers"]


def client_error(code):
    return ClientError({"Error": {"Code": code, "Message": SECRET}}, "Converse")


def test_new_chat_gets_a_session_and_is_saved(fakes):
    status, body, headers = call()
    assert status == 200
    assert handler.is_uuid(body["session_id"])
    assert set(body) == {"session_id", "answer", "citations", "notice", "truncated"}
    assert headers["Cache-Control"] == "no-store"
    assert fakes[1].saved == [("user-1", body["session_id"], SECRET, RESULT)]


def test_user_session_and_request_are_sent_with_the_model_call(fakes):
    _, body, _ = call()
    assert fakes[0].metadata == {
        "user_id": "user-1",
        "session_id": body["session_id"],
        "request_id": "r1",
    }


def test_existing_session_is_loaded_for_the_token_user(fakes):
    status, body, _ = call({"message": "Q", "session_id": SESSION, "user_id": "user-2"})
    assert (status, body["session_id"]) == (200, SESSION)
    assert fakes[1].loaded == [("user-1", SESSION)]


@pytest.mark.parametrize(("groups", "status"), [("devops", 200), ("clinician", 403)])
def test_user_ip_is_logged(fakes, caplog, groups, status):
    context = {
        "identity": {"sourceIp": "203.0.113.7"},
        "authorizer": {"claims": {"sub": "user-1", "cognito:groups": groups}},
    }
    with caplog.at_level(logging.INFO):
        assert call(requestContext=context, headers={"X-Forwarded-For": "1.2.3.4"})[0] == status
    assert json.loads(caplog.records[-1].message)["source_ip"] == "203.0.113.7"


@pytest.mark.parametrize("groups", ["devops", "clinician,devops"])
def test_devops_group_is_allowed(fakes, groups):
    assert call(groups=groups)[0] == 200


@pytest.mark.parametrize("groups", [None, "clinician", "devops-readonly", "not devops"])
def test_other_groups_are_refused(fakes, groups):
    assert call(groups=groups)[0] == 403
    assert fakes[1].loaded == []


@pytest.mark.parametrize("context", [None, {}, {"authorizer": None}, {"authorizer": {}}])
def test_no_identity_is_refused(fakes, context):
    assert call(requestContext=context)[0] == 401


@pytest.mark.parametrize(
    "body",
    [
        "",
        "not json",
        "[]",
        {},
        {"message": "  "},
        {"message": 5},
        {"message": "x" * (handler.MAX_MESSAGE_CHARS + 1)},
        {"message": "Q", "session_id": "abc"},
        {"message": "Q", "session_id": SESSION + "\n"},
        {"message": "Q", "session_id": 1},
    ],
)
def test_invalid_input_is_refused(fakes, body):
    status, response, _ = call(body)
    assert status == 422
    assert response["error"]


def test_base64_body(fakes):
    encoded = base64.b64encode(json.dumps({"message": "Q"}).encode()).decode()
    assert call(encoded, isBase64Encoded=True)[0] == 200
    assert call("%%%", isBase64Encoded=True)[0] == 422


@pytest.mark.parametrize(
    ("error", "status"),
    [
        (ReadTimeoutError(endpoint_url="x"), 504),
        (client_error("ThrottlingException"), 503),
        (client_error("AccessDeniedException"), 500),
        (RuntimeError(SECRET), 500),
    ],
)
def test_failures_are_reported_without_details(fakes, caplog, error, status):
    fakes[0].error = error
    with caplog.at_level(logging.INFO):
        code, body, _ = call()
    assert code == status
    assert set(body) == {"error"}
    assert SECRET not in json.dumps(body) + caplog.text
    assert fakes[1].saved == []


def test_answer_is_returned_when_saving_fails(fakes, caplog):
    fakes[1].save_error = client_error("AccessDeniedException")
    with caplog.at_level(logging.INFO):
        assert call()[0] == 200
    assert "history not saved" in caplog.text
    assert SECRET not in caplog.text


def test_logs_have_metadata_but_no_chat_text(fakes, caplog):
    with caplog.at_level(logging.INFO):
        call()
    log = json.loads(caplog.records[-1].message)
    assert log["status"] == 200
    assert log["user_id"] == "user-1"
    assert log["citations"] == ["RB-001"]
    assert log["outputTokens"] == 2
    assert SECRET not in caplog.text
    assert "secret-answer-text" not in caplog.text


@pytest.mark.parametrize("outcome", ["input_blocked", "output_blocked"])
def test_blocked_turn_is_not_saved_and_only_the_outcome_is_logged(fakes, caplog, outcome):
    fakes[0].result = RESULT | {"answer": "Blocked.", "citations": [], "guardrail": outcome}
    with caplog.at_level(logging.INFO):
        status, body, _ = call()
    assert (status, body["answer"]) == (200, "Blocked.")
    assert fakes[1].saved == []
    assert json.loads(caplog.records[-1].message)["guardrail"] == outcome
    assert SECRET not in caplog.text


def test_masked_answer_is_saved(fakes):
    fakes[0].result = RESULT | {"answer": "Mail {EMAIL}", "guardrail": "output_masked"}
    call()
    assert fakes[1].saved[0][3]["answer"] == "Mail {EMAIL}"


def published(capsys):
    """Return the names of the metrics set to 1, and the printed line."""
    line = capsys.readouterr().out
    data = json.loads(line)
    (directive,) = data["_aws"]["CloudWatchMetrics"]
    assert directive["Namespace"] == "DevOpsAssistant"
    assert directive["Dimensions"] == [["FunctionName"]]
    names = [metric["Name"] for metric in directive["Metrics"]]
    assert len(names) == 8
    assert {data[name] for name in names} <= {0, 1}
    return {name for name in names if data[name]}, line


@pytest.mark.parametrize(
    ("changes", "expected"),
    [
        ({}, {"CitedAnswers"}),
        ({"citations": []}, {"UncitedAnswers"}),
        ({"citations": [], "runbooks_found": 0}, {"UncitedAnswers", "NoRunbookFound"}),
        (
            {"citations": [], "runbooks_found": None, "guardrail": "input_blocked"},
            {"InputBlocked"},
        ),
        (
            {"citations": [], "runbooks_found": None, "guardrail": "output_blocked"},
            {"OutputBlocked"},
        ),
        ({"guardrail": "output_masked"}, {"CitedAnswers", "OutputMasked"}),
        ({"truncated": True}, {"CitedAnswers", "TruncatedAnswers"}),
    ],
)
def test_metrics_match_the_outcome(fakes, capsys, changes, expected):
    fakes[0].result = RESULT | changes
    call()
    assert published(capsys)[0] == expected


def test_failed_save_is_counted(fakes, capsys):
    fakes[1].save_error = client_error("AccessDeniedException")
    call()
    assert published(capsys)[0] == {"CitedAnswers", "HistorySaveErrors"}


def test_failed_request_publishes_no_metrics(fakes, capsys):
    fakes[0].error = RuntimeError(SECRET)
    call()
    assert capsys.readouterr().out == ""


def test_metrics_have_no_user_or_chat_text(fakes, capsys):
    call()
    _, line = published(capsys)
    for text in ("user-1", SECRET, "secret-answer-text"):
        assert text not in line

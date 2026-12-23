"""uvx --with boto3 pytest tests/unit"""

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).parents[2] / "app" / "chat"))

from assistant import NOT_FROM_RUNBOOKS, Assistant, Settings


def result(number, score):
    return {"content": {"text": f"# RB-00{number}: Title {number}\n\nSteps"}, "score": score}


class FakeRetriever:
    def __init__(self, *responses):
        self.responses = list(responses)
        self.queries = []

    def retrieve(self, **request):
        self.queries.append(request["retrievalQuery"]["text"])
        return {"retrievalResults": self.responses.pop(0)}


class FakeModel:
    def __init__(self, text, stop_reason="end_turn", guardrail=None):
        self.text, self.stop_reason = text, stop_reason
        self.guardrail = guardrail or {}
        self.request = None
        self.guarded = []

    def apply_guardrail(self, **request):
        self.guarded.append((request["source"], request["content"][0]["text"]["text"]))
        return self.guardrail.get(request["source"], {"action": "NONE", "outputs": [], "assessments": []})

    def converse(self, **request):
        self.request = request
        return {
            "output": {"message": {"content": [{"text": self.text}]}},
            "stopReason": self.stop_reason,
            "usage": {"inputTokens": 10, "outputTokens": 5},
        }


def ask(retriever, model, question="Q", history=()):
    return Assistant(Settings("KB"), retriever, model).answer(question, history)


def sent_prompt(model):
    return model.request["messages"][-1]["content"][0]["text"]


def test_cites_only_the_runbooks_used():
    model = FakeModel("Restart it [RB-001].")
    answer = ask(FakeRetriever([result(1, 0.9), result(2, 0.8)]), model)
    assert answer["citations"] == [{"id": "RB-001", "title": "Title 1"}]
    assert answer["runbooks_found"] == 2
    assert answer["notice"] is None


def test_weak_matches_are_not_sent_and_answer_is_labelled():
    model = FakeModel("General advice.")
    answer = ask(FakeRetriever([result(1, 0.6)]), model)
    assert "RB-001" not in sent_prompt(model)
    assert answer["citations"] == []
    assert answer["runbooks_found"] == 0
    assert answer["notice"] == NOT_FROM_RUNBOOKS


def test_only_bracketed_ids_count_as_citations():
    results = [result(1, 0.9), result(2, 0.8), result(3, 0.8)]
    answer = ask(FakeRetriever(results), FakeModel("RB-003 doesn't apply. Do this [RB-001, RB-002]."))
    assert [c["id"] for c in answer["citations"]] == ["RB-001", "RB-002"]


def test_invented_citation_is_not_trusted():
    answer = ask(FakeRetriever([result(1, 0.9)]), FakeModel("Do this [RB-999]."))
    assert answer["citations"] == []
    assert answer["notice"] == NOT_FROM_RUNBOOKS


CITED = [{"id": "RB-001", "title": "Title 1"}]
HISTORY = [
    {"role": "user", "text": "Portal 502"},
    {"role": "assistant", "text": "Roll back", "citations": CITED},
    {"role": "user", "text": "I did that"},
    {"role": "assistant", "text": "Good", "citations": []},
]


def test_follow_up_uses_the_last_cited_runbook():
    retriever = FakeRetriever([], [result(1, 0.9), result(2, 0.7)])
    model = FakeModel("Next [RB-001].")
    answer = ask(retriever, model, "What next?", HISTORY)
    assert retriever.queries == ["What next?", "Title 1"]
    assert "RB-001" in sent_prompt(model)
    assert "RB-002" not in sent_prompt(model)
    assert [m["role"] for m in model.request["messages"]] == ["user", "assistant"] * 2 + ["user"]
    assert answer["citations"] == CITED


def test_new_topic_does_not_use_the_last_cited_runbook():
    retriever = FakeRetriever([result(2, 0.9)])
    ask(retriever, FakeModel("x"), "New topic", HISTORY)
    assert retriever.queries == ["New topic"]


def test_no_second_search_when_nothing_was_cited():
    retriever = FakeRetriever([])
    ask(retriever, FakeModel("x"), "And?", HISTORY[2:])
    assert retriever.queries == ["And?"]


def test_metadata_is_sent_with_the_model_call():
    model = FakeModel("x")
    Assistant(Settings("KB"), FakeRetriever([]), model).answer("Q", metadata={"user_id": "u1"})
    assert model.request["requestMetadata"] == {"user_id": "u1"}


def test_no_metadata_is_not_sent():
    model = FakeModel("x")
    ask(FakeRetriever([]), model)
    assert "requestMetadata" not in model.request


def test_truncated_answer_is_flagged():
    assert ask(FakeRetriever([]), FakeModel("Partial", "max_tokens"))["truncated"]


def test_empty_answer_is_an_error():
    with pytest.raises(RuntimeError, match="max_tokens"):
        ask(FakeRetriever([]), FakeModel("", "max_tokens"))


def intervened(text, action):
    return {
        "action": "GUARDRAIL_INTERVENED",
        "outputs": [{"text": text}],
        "assessments": [{"sensitiveInformationPolicy": {"piiEntities": [{"action": action}]}}],
    }


def ask_guarded(model, question="Q"):
    settings = Settings("KB", guardrail_id="g1", guardrail_version="1")
    return Assistant(settings, FakeRetriever([result(1, 0.9)]), model).answer(question)


def test_guardrail_checks_question_and_answer_only():
    model = FakeModel("Restart it [RB-001].")
    answer = ask_guarded(model, "Portal 502")
    assert model.guarded == [("INPUT", "Portal 502"), ("OUTPUT", "Restart it [RB-001].")]
    assert answer["guardrail"] is None


def test_blocked_question_never_reaches_the_model():
    model = FakeModel("x", guardrail={"INPUT": intervened("Blocked.", "BLOCKED")})
    answer = ask_guarded(model)
    assert model.request is None
    assert answer["answer"] == "Blocked."
    assert answer["guardrail"] == "input_blocked"
    assert answer["usage"] == {"inputTokens": 0, "outputTokens": 0}


def test_blocked_answer_is_replaced():
    model = FakeModel("Bad [RB-001].", guardrail={"OUTPUT": intervened("Blocked.", "BLOCKED")})
    answer = ask_guarded(model)
    assert (answer["answer"], answer["citations"]) == ("Blocked.", [])
    assert answer["guardrail"] == "output_blocked"


def test_masked_answer_keeps_its_citations():
    masked = "Mail {EMAIL} [RB-001]."
    model = FakeModel("Mail a@b.c [RB-001].", guardrail={"OUTPUT": intervened(masked, "ANONYMIZED")})
    answer = ask_guarded(model)
    assert answer["answer"] == masked
    assert answer["citations"] == [{"id": "RB-001", "title": "Title 1"}]
    assert answer["guardrail"] == "output_masked"


def test_no_guardrail_configured_skips_the_checks():
    model = FakeModel("x")
    ask(FakeRetriever([]), model)
    assert model.guarded == []

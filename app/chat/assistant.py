"""DevOps assistant: answers a question from the runbooks, with citations."""

import re
from dataclasses import dataclass
from pathlib import Path

SYSTEM_PROMPT = (Path(__file__).parent / "system-prompt.txt").read_text().strip()
NOT_FROM_RUNBOOKS = "Not from internal runbooks. Verify before applying."

RUNBOOK_TITLE = re.compile(r"#\s*(RB-\d+):\s*(.+)")
CITATION = re.compile(r"\[[^\]]*RB-\d+[^\]]*\]")  # [RB-001] or [RB-001, RB-002]
RUNBOOK_ID = re.compile(r"RB-\d+")


@dataclass(frozen=True)
class Settings:
    knowledge_base_id: str
    model_id: str = "ca.anthropic.claude-haiku-5-5"
    max_tokens: int = 2048
    max_runbooks: int = 3
    min_score: float = 0.62  # measured: matching questions 0.64+, unrelated ones up to 0.60
    guardrail_id: str | None = None
    guardrail_version: str | None = None


@dataclass(frozen=True)
class Runbook:
    id: str
    title: str
    text: str
    score: float


class Assistant:
    def __init__(self, settings, retriever, model):
        """retriever: bedrock-agent-runtime client. model: bedrock-runtime client."""
        self.settings = settings
        self.retriever = retriever
        self.model = model

    def answer(self, question, history=(), metadata=None):
        """history: earlier messages, oldest first, as returned by History.load.
        metadata: strings saved with the model invocation log, such as the user ID."""
        outcome, guarded = self._guard("INPUT", question)
        if outcome == "blocked":
            return blocked(guarded, "input_blocked")

        runbooks = self._find_runbooks(question, history)
        messages = [{"role": m["role"], "content": [{"text": m["text"]}]} for m in history]
        messages.append({"role": "user", "content": [{"text": build_prompt(question, runbooks)}]})

        response = self.model.converse(
            modelId=self.settings.model_id,
            system=[{"text": SYSTEM_PROMPT}],
            messages=messages,
            inferenceConfig={"maxTokens": self.settings.max_tokens},
            **({"requestMetadata": metadata} if metadata else {}),
        )
        blocks = response["output"]["message"]["content"]
        text = "".join(block.get("text", "") for block in blocks).strip()
        if not text:
            raise RuntimeError(f"empty model answer ({response['stopReason']})")

        outcome, text = self._guard("OUTPUT", text)
        if outcome == "blocked":
            return blocked(text, "output_blocked", response["usage"])

        cited = set(RUNBOOK_ID.findall(" ".join(CITATION.findall(text))))
        citations = [{"id": r.id, "title": r.title} for r in runbooks if r.id in cited]
        return {
            "answer": text,
            "citations": citations,
            "runbooks_found": len(runbooks),
            "notice": None if citations else NOT_FROM_RUNBOOKS,
            "truncated": response["stopReason"] == "max_tokens",
            "usage": usage(response["usage"]),
            "guardrail": "output_masked" if outcome == "masked" else None,
        }

    def _guard(self, source, text):
        """Return (outcome, text). outcome: None, "blocked" or "masked"."""
        if not self.settings.guardrail_id:
            return None, text

        # apply guardrail
        response = self.model.apply_guardrail(
            guardrailIdentifier=self.settings.guardrail_id,
            guardrailVersion=self.settings.guardrail_version,
            source=source,
            content=[{"text": {"text": text}}],
        )

        # when intervend
        if response["action"] != "GUARDRAIL_INTERVENED":
            return None, text
        guarded = "".join(output["text"] for output in response["outputs"])
        return ("blocked" if has_block(response["assessments"]) else "masked"), guarded

    def _find_runbooks(self, question, history):
        runbooks = self._search(question)
        if runbooks:
            return runbooks
        # A follow-up such as "what next?" finds nothing on its own: use the last cited runbooks.
        for message in reversed(history):
            if message.get("citations"):
                cited = {c["id"] for c in message["citations"]}
                titles = "\n".join(c["title"] for c in message["citations"])
                return [r for r in self._search(titles) if r.id in cited]
        return []

    def _search(self, query):
        response = self.retriever.retrieve(
            knowledgeBaseId=self.settings.knowledge_base_id,
            retrievalQuery={"text": query},
            retrievalConfiguration={
                "vectorSearchConfiguration": {"numberOfResults": self.settings.max_runbooks}
            },
        )
        runbooks = []
        for result in response["retrievalResults"]:
            text = result["content"]["text"]
            title = RUNBOOK_TITLE.search(text)
            if title and result["score"] >= self.settings.min_score:
                runbooks.append(Runbook(title[1], title[2].strip(), text, result["score"]))
        return runbooks


def build_prompt(question, runbooks):
    parts = [f'<runbook id="{r.id}">\n{r.text}\n</runbook>' for r in runbooks]
    return "\n\n".join([*parts, question])


def usage(model_usage=None):
    model_usage = model_usage or {}
    return {key: model_usage.get(key, 0) for key in ("inputTokens", "outputTokens")}


def blocked(message, guardrail, model_usage=None):
    return {
        "answer": message,
        "citations": [],
        "runbooks_found": None,
        "notice": None,
        "truncated": False,
        "usage": usage(model_usage),
        "guardrail": guardrail,
    }


def has_block(value):
    if isinstance(value, dict):
        return value.get("action") == "BLOCKED" or any(has_block(v) for v in value.values())
    if isinstance(value, list):
        return any(has_block(v) for v in value)
    return False

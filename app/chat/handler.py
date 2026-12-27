"""Lambda handler for POST /chat, behind API Gateway with a Cognito authorizer.

Request:  {"message": "...", "session_id": "<uuid>"}   no session_id starts a new chat
Response: {"session_id", "answer", "citations", "notice", "truncated"}
Error:    {"error": "..."}

Logs never contain question or answer text.
"""

import base64
import json
import logging
import os
import re
import time
import uuid
from functools import lru_cache

import boto3
from assistant import Assistant, Settings
from botocore.config import Config
from botocore.exceptions import (
    BotoCoreError,
    ClientError,
    ConnectTimeoutError,
    ReadTimeoutError,
)
from history import History

ALLOWED_GROUP = "devops"
MAX_MESSAGE_CHARS = 10_000  # room for a pasted log extract
BLOCKED = {"input_blocked", "output_blocked"}
METRICS_NAMESPACE = "DevOpsAssistant"
BUSY_ERRORS = {"ThrottlingException", "ServiceUnavailableException", "ModelNotReadyException"}

logger = logging.getLogger("chat")
logger.setLevel(logging.INFO)


class RequestError(Exception):
    def __init__(self, status, message):
        super().__init__(message)
        self.status = status
        self.message = message


@lru_cache
def services():
    """Clients are created once and reused between requests."""
    # API Gateway gives up after 29 s. A second model call would not fit.
    model_config = Config(connect_timeout=3, read_timeout=20, retries={"total_max_attempts": 1})
    config = Config(
        connect_timeout=2, read_timeout=4, retries={"mode": "standard", "total_max_attempts": 2}
    )
    settings = {"knowledge_base_id": os.environ["KNOWLEDGE_BASE_ID"]}
    if os.environ.get("MODEL_ID"):
        settings["model_id"] = os.environ["MODEL_ID"]
    if os.environ.get("GUARDRAIL_ID"):
        settings["guardrail_id"] = os.environ["GUARDRAIL_ID"]
        settings["guardrail_version"] = os.environ["GUARDRAIL_VERSION"]
    assistant = Assistant(
        Settings(**settings),
        retriever=boto3.client("bedrock-agent-runtime", config=config),
        model=boto3.client("bedrock-runtime", config=model_config),
    )
    table = boto3.resource("dynamodb", config=config).Table(os.environ["CHAT_TABLE"])
    return assistant, History(table)


def lambda_handler(event, context):
    """Lambda entrypoint."""
    started = time.monotonic()
    request = event.get("requestContext") or {}
    log = {
        "request_id": request.get("requestId"),
        "source_ip": (request.get("identity") or {}).get("sourceIp"),
    }
    try:
        status, body = 200, chat(event, log)
    except RequestError as error:
        status, body = error.status, {"error": error.message}
    except (ReadTimeoutError, ConnectTimeoutError) as error:
        log["error"] = type(error).__name__
        status, body = 504, {"error": "The assistant took too long. Try again."}
    except Exception as error:  # noqa: BLE001 - last resort: clean 500, no details leaked
        log["error"], log["at"] = describe(error)
        if log["error"] in BUSY_ERRORS:
            status, body = 503, {"error": "The assistant is busy. Try again shortly."}
        else:
            status, body = 500, {"error": "Something went wrong."}

    log |= {"status": status, "duration_ms": round((time.monotonic() - started) * 1000)}
    logger.log(logging.ERROR if status >= 500 else logging.INFO, json.dumps(log))
    return {
        "statusCode": status,
        "headers": {"Content-Type": "application/json", "Cache-Control": "no-store"},
        "body": json.dumps(body),
    }


def chat(event, log):
    user_id = authorize(event, log)
    message, session_id = parse_body(event)
    session_id = session_id or str(uuid.uuid4())
    log["session_id"] = session_id

    assistant, history = services()
    metadata = {"user_id": user_id, "session_id": session_id}
    if log["request_id"]:
        metadata["request_id"] = log["request_id"]
    result = assistant.answer(message, history.load(user_id, session_id), metadata)
    log |= result["usage"]
    log["citations"] = [c["id"] for c in result["citations"]]
    log["runbooks_found"] = result["runbooks_found"]
    log["truncated"] = result["truncated"]
    log["guardrail"] = result["guardrail"]

    if result["guardrail"] not in BLOCKED:
        try:
            history.save(user_id, session_id, message, result)
        except (BotoCoreError, ClientError) as error:  # the user still gets the answer
            log["save_error"], _ = describe(error)
            logger.error(json.dumps({"request_id": log["request_id"], "error": "history not saved"}))

    publish_metrics(result, history_saved="save_error" not in log)
    return {
        "session_id": session_id,
        **{key: result[key] for key in ("answer", "citations", "notice", "truncated")},
    }


def publish_metrics(result, history_saved):
    """Print one line in CloudWatch embedded metric format. Each metric is 0 or 1."""
    guardrail = result["guardrail"]
    answered = guardrail not in BLOCKED
    metrics = {
        "CitedAnswers": answered and bool(result["citations"]),
        "UncitedAnswers": answered and not result["citations"],
        "NoRunbookFound": answered and result["runbooks_found"] == 0,
        "InputBlocked": guardrail == "input_blocked",
        "OutputBlocked": guardrail == "output_blocked",
        "OutputMasked": guardrail == "output_masked",
        "TruncatedAnswers": result["truncated"],
        "HistorySaveErrors": not history_saved,
    }
    line = {
        "_aws": {
            "Timestamp": int(time.time() * 1000),
            "CloudWatchMetrics": [
                {
                    "Namespace": METRICS_NAMESPACE,
                    "Dimensions": [["FunctionName"]],
                    "Metrics": [{"Name": name, "Unit": "Count"} for name in metrics],
                }
            ],
        },
        "FunctionName": os.environ.get("AWS_LAMBDA_FUNCTION_NAME", "local"),
        **{name: int(value) for name, value in metrics.items()},
    }
    print(json.dumps(line), flush=True)


def authorize(event, log):
    """Return the user ID. Identity comes only from the token claims checked by API Gateway."""
    authorizer = (event.get("requestContext") or {}).get("authorizer") or {}
    claims = authorizer.get("claims") or {}
    user_id = claims.get("sub")
    if not user_id:
        raise RequestError(401, "Sign in first.")
    log["user_id"] = user_id
    # API Gateway passes the groups as one string: "devops" or "devops,other"
    if ALLOWED_GROUP not in str(claims.get("cognito:groups", "")).split(","):
        raise RequestError(403, "You don't have access to the DevOps assistant.")
    return user_id


def parse_body(event):
    try:
        raw = event.get("body") or ""
        if event.get("isBase64Encoded"):
            raw = base64.b64decode(raw, validate=True).decode()
        body = json.loads(raw)
    except ValueError:
        raise RequestError(422, "The request body must be JSON.") from None
    if not isinstance(body, dict):
        raise RequestError(422, "The request body must be a JSON object.")

    message, session_id = body.get("message"), body.get("session_id")
    if not isinstance(message, str) or not message.strip():
        raise RequestError(422, "message is required.")
    if len(message) > MAX_MESSAGE_CHARS:
        raise RequestError(422, f"message is longer than {MAX_MESSAGE_CHARS} characters.")
    if session_id is not None and not is_uuid(session_id):
        raise RequestError(422, "session_id must be a UUID.")
    return message.strip(), session_id


def is_uuid(value):
    return isinstance(value, str) and bool(
        re.fullmatch(r"[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}", value)
    )


def describe(error):
    """Error name and code location. The message is left out: it may quote the user's text."""
    name = type(error).__name__
    if isinstance(error, ClientError):
        name = error.response["Error"]["Code"]
    frame = error.__traceback__
    while frame.tb_next and frame.tb_next.tb_frame.f_code.co_filename.startswith(
        os.path.dirname(os.path.abspath(__file__))
    ):
        frame = frame.tb_next
    return name, f"{os.path.basename(frame.tb_frame.f_code.co_filename)}:{frame.tb_lineno}"

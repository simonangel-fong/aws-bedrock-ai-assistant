# lambda_chat.tf

locals {
  chat_name     = "${local.name_prefix}-chat"
  chat_dir      = "${path.root}/../../../app/chat"
  chat_model_id = "ca.anthropic.claude-haiku-5-5"

  chat_model_regions = ["ca-central-1", "ca-west-1"]
  chat_profile_arn   = "arn:aws:bedrock:${local.region}:${local.account_id}:inference-profile/${local.chat_model_id}"
}

data "archive_file" "chat" {
  type        = "zip"
  output_path = "${path.root}/.terraform/chat.zip"

  dynamic "source" {
    for_each = toset(["assistant.py", "handler.py", "history.py", "system-prompt.txt"])

    content {
      filename = source.value
      content  = file("${local.chat_dir}/${source.value}")
    }
  }
}

# ##############################
# IAM: execution role
# ##############################
data "aws_iam_policy_document" "chat_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "chat" {
  statement {
    sid       = "InvokeModelProfile"
    actions   = ["bedrock:InvokeModel"]
    resources = [local.chat_profile_arn]
  }

  statement {
    sid     = "InvokeModelInCanada"
    actions = ["bedrock:InvokeModel"]
    resources = [
      for region in local.chat_model_regions :
      "arn:aws:bedrock:${region}::foundation-model/${trimprefix(local.chat_model_id, "ca.")}"
    ]

    condition {
      test     = "StringEquals"
      variable = "bedrock:InferenceProfileArn"
      values   = [local.chat_profile_arn]
    }
  }

  statement {
    sid     = "ApplyGuardrail"
    actions = ["bedrock:ApplyGuardrail"]
    resources = concat(
      [aws_bedrock_guardrail.main.guardrail_arn],
      [for region in local.chat_model_regions : "arn:aws:bedrock:${region}:${local.account_id}:guardrail-profile/ca.guardrail.v1:0"],
    )
  }

  statement {
    sid       = "SearchRunbooks"
    actions   = ["bedrock:Retrieve"]
    resources = [aws_bedrockagent_knowledge_base.runbooks.arn]
  }

  statement {
    sid       = "ReadWriteChats"
    actions   = ["dynamodb:Query", "dynamodb:PutItem"]
    resources = [aws_dynamodb_table.chat.arn]
  }

  statement {
    sid       = "WriteTraces"
    actions   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
    resources = ["*"]
  }

  statement {
    sid       = "WriteLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.chat.arn}:*"]
  }
}

resource "aws_iam_role" "chat" {
  name                 = local.chat_name
  description          = "Execution role for the chat Lambda."
  assume_role_policy   = data.aws_iam_policy_document.chat_trust.json
  permissions_boundary = local.permissions_boundary
}

resource "aws_iam_role_policy" "chat" {
  name   = "chat"
  role   = aws_iam_role.chat.id
  policy = data.aws_iam_policy_document.chat.json
}

# ##############################
# Lambda
# ##############################
resource "aws_cloudwatch_log_group" "chat" {
  # checkov:skip=CKV_AWS_338:60-day retention, same as the invocation logs
  name              = "/aws/lambda/${local.chat_name}"
  retention_in_days = 60
  kms_key_id        = data.aws_kms_alias.logs.target_key_arn
}

resource "aws_lambda_function" "chat" {
  # checkov:skip=CKV_AWS_115:Throttled by API Gateway
  # checkov:skip=CKV_AWS_116:Synchronous calls only, no dead letter queue needed
  # checkov:skip=CKV_AWS_117:Outside the VPC on purpose, no patient data
  # checkov:skip=CKV_AWS_173:No secrets in the environment variables
  # checkov:skip=CKV_AWS_272:Code is deployed by Terraform only
  function_name = local.chat_name
  description   = "DevOps assistant: answers questions from the runbooks."
  role          = aws_iam_role.chat.arn

  runtime          = "python3.13"
  architectures    = ["arm64"]
  handler          = "handler.lambda_handler"
  filename         = data.archive_file.chat.output_path
  source_code_hash = data.archive_file.chat.output_base64sha256

  tracing_config {
    mode = "Active"
  }

  memory_size = 512
  timeout     = 28

  environment {
    variables = {
      KNOWLEDGE_BASE_ID = aws_bedrockagent_knowledge_base.runbooks.id
      CHAT_TABLE        = aws_dynamodb_table.chat.name
      MODEL_ID          = local.chat_model_id
      GUARDRAIL_ID      = aws_bedrock_guardrail.main.guardrail_id
      GUARDRAIL_VERSION = aws_bedrock_guardrail_version.main.version
    }
  }

  depends_on = [aws_iam_role_policy.chat, aws_cloudwatch_log_group.chat]
}

# lambda_chat.tf

# ##############################
# Archive function file
# ##############################
data "archive_file" "lambda_chat" {
  type        = "zip"
  output_path = "${path.root}/.terraform/chat.zip"

  dynamic "source" {
    for_each = toset(["assistant.py", "handler.py", "history.py", "system-prompt.txt"])

    content {
      filename = source.value
      content  = file("${local.lambda_chat_dir}/${source.value}")
    }
  }
}

# ##############################
# Lambda function
# ##############################
resource "aws_lambda_function" "lambda_chat" {
  # checkov:skip=CKV_AWS_115:Throttled by API Gateway
  # checkov:skip=CKV_AWS_116:Synchronous calls only, no dead letter queue needed
  # checkov:skip=CKV_AWS_117:Outside the VPC on purpose, no patient data
  # checkov:skip=CKV_AWS_173:No secrets in the environment variables
  function_name = local.lambda_chat_name
  # checkov:skip=CKV_AWS_272:Code is deployed by Terraform only
  description = "DevOps assistant: answers questions from the runbooks."
  role        = aws_iam_role.lambda_chat.arn

  runtime          = "python3.13"
  architectures    = ["arm64"]
  handler          = "handler.lambda_handler"
  filename         = data.archive_file.lambda_chat.output_path
  source_code_hash = data.archive_file.lambda_chat.output_base64sha256

  tracing_config {
    mode = "Active"
  }

  memory_size = 512
  timeout     = 28

  environment {
    variables = {
      KNOWLEDGE_BASE_ID = aws_bedrockagent_knowledge_base.runbooks.id
      CHAT_TABLE        = aws_dynamodb_table.chat.name
      MODEL_ID          = local.bedrock_model_id_chat
      GUARDRAIL_ID      = aws_bedrock_guardrail.main.guardrail_id
      GUARDRAIL_VERSION = aws_bedrock_guardrail_version.main.version
    }
  }

  depends_on = [
    aws_iam_role_policy.lambda_chat,
    aws_cloudwatch_log_group.lambda_chat
  ]
}

# ##############################
# Cloudwatch log group
# ##############################
resource "aws_cloudwatch_log_group" "lambda_chat" {
  name = "/aws/lambda/${local.lambda_chat_name}"
  # checkov:skip=CKV_AWS_338:60-day retention, same as the invocation logs
  retention_in_days = 60
  kms_key_id        = data.aws_kms_alias.logs.target_key_arn
}

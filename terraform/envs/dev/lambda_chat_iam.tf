# lambda_chat_iam.tf

# ##############################
# IAM policy
# ##############################
# trust policy
data "aws_iam_policy_document" "lambda_trust_chat" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

# identity policy
data "aws_iam_policy_document" "lambda_chat" {
  statement {
    sid       = "InvokeModelProfile"
    actions   = ["bedrock:InvokeModel"]
    resources = [local.bedrock_inference_profile_arn]
  }

  statement {
    sid     = "InvokeModelInCanada"
    actions = ["bedrock:InvokeModel"]
    resources = [
      for region in local.bedrock_model_regions :
      "arn:aws:bedrock:${region}::foundation-model/${trimprefix(local.bedrock_model_id_chat, "ca.")}"
    ]

    condition {
      test     = "StringEquals"
      variable = "bedrock:InferenceProfileArn"
      values   = [local.bedrock_inference_profile_arn]
    }
  }

  statement {
    sid     = "ApplyGuardrail"
    actions = ["bedrock:ApplyGuardrail"]
    resources = concat(
      [aws_bedrock_guardrail.main.guardrail_arn],
      [for region in local.bedrock_model_regions : "arn:aws:bedrock:${region}:${local.account_id}:guardrail-profile/ca.guardrail.v1:0"],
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
    resources = ["${aws_cloudwatch_log_group.lambda_chat.arn}:*"]
  }
}

# ##############################
# IAM Role: Lambda chat
# ##############################
resource "aws_iam_role" "lambda_chat" {
  name                 = local.lambda_chat_name
  description          = "Execution role for the chat Lambda."
  assume_role_policy   = data.aws_iam_policy_document.lambda_trust_chat.json
  permissions_boundary = local.permissions_boundary
}

resource "aws_iam_role_policy" "lambda_chat" {
  name   = "chat"
  role   = aws_iam_role.lambda_chat.id
  policy = data.aws_iam_policy_document.lambda_chat.json
}

# iam_plan.tf

locals {
  plan_role_name  = "${local.project_name}-gh-plan"
  plan_role_arn   = "arn:aws:iam::${local.account_id}:role/${local.plan_role_name}"
  plan_policy_arn = "arn:aws:iam::${local.account_id}:policy/${local.plan_role_name}-*"
}

# ##############################
# IAM: Trust policy
# ##############################
data "aws_iam_policy_document" "gh_plan_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [data.aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${local.github_sub_prefix}:pull_request"]
    }
  }
}

# ##############################
# IAM Policy: deny-data
# ##############################
data "aws_iam_policy_document" "gh_plan_deny_data" {
  statement {
    sid     = "DenyOtherFiles"
    effect  = "Deny"
    actions = ["s3:GetObject*"]
    not_resources = concat(
      [for key in values(local.state_key) : "${local.state_bucket_arn}/${key}"],
      ["arn:aws:s3:::${local.dev_prefix}-${local.account_id}/*"],
    )
  }

  statement {
    sid    = "DenyData"
    effect = "Deny"
    actions = [
      "athena:GetQueryResults*",
      "cloudtrail:LookupEvents",
      "cognito-idp:AdminGet*",
      "cognito-idp:AdminList*",
      "cognito-idp:ListUsers*",
      "dynamodb:BatchGetItem",
      "dynamodb:GetItem",
      "dynamodb:GetRecords",
      "dynamodb:PartiQL*",
      "dynamodb:Query",
      "dynamodb:Scan",
      "kms:Decrypt",
      "logs:FilterLogEvents",
      "logs:GetLog*Events",
      "logs:GetLogObject",
      "logs:GetLogRecord",
      "logs:GetQueryResults",
      "logs:StartLiveTail",
      "logs:StartQuery",
      "logs:Unmask",
      "secretsmanager:GetSecretValue",
      "ssm:GetParameter*",
      "xray:BatchGet*",
      "xray:Get*",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "DenyOtherFunctions"
    effect = "Deny"
    actions = [
      "lambda:GetFunction",
      "lambda:GetFunctionConfiguration",
      "lambda:ListFunctions",
      "lambda:ListVersionsByFunction",
    ]
    not_resources = ["arn:aws:lambda:${local.region}:${local.account_id}:function:${local.dev_prefix}-*"]
  }

  statement {
    sid       = "DenyApiKeys"
    effect    = "Deny"
    actions   = ["apigateway:GET"]
    resources = ["arn:aws:apigateway:*::/apikeys*"]
  }
}

# ##############################
# IAM Role
# ##############################
resource "aws_iam_role" "gh_plan" {
  name                 = local.plan_role_name
  description          = "Read-only role to plan pull requests for GitHub Actions."
  assume_role_policy   = data.aws_iam_policy_document.gh_plan_trust.json
  max_session_duration = 3600
}

resource "aws_iam_policy" "gh_plan_deny_data" {
  name        = "${local.plan_role_name}-deny-data"
  description = "Deny reading chats, logs, users and other files."
  policy      = data.aws_iam_policy_document.gh_plan_deny_data.json
}

resource "aws_iam_role_policy_attachment" "gh_plan" {
  for_each = {
    read-only = "arn:aws:iam::aws:policy/ReadOnlyAccess"
    deny-data = aws_iam_policy.gh_plan_deny_data.arn
  }

  role       = aws_iam_role.gh_plan.name
  policy_arn = each.value
}

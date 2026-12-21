# iam_model_eval.tf
#
# Model evaluation. Synthetic data only.
#
#   gh-eval        `eval` environment  calls the candidates, saves responses, starts judge jobs
#   bedrock-eval   Bedrock service     runs the judge jobs: reads input/, calls the judge, writes output/
#
# Both roles are limited to the evaluation/ folder of the project bucket (05_s3_project.tf).
#
# Both roles can use any Bedrock model while the evaluation is in development.
# TODO: limit them to the candidates (Canada routes) and the judge before any real data is used.

locals {
  eval_folder_arn = "${local.project_bucket_arn}/evaluation"

  eval_role_name = {
    gh-eval      = "${local.project_name}-gh-eval"
    bedrock-eval = "${local.project_name}-bedrock-eval"
  }
  eval_role_arn   = { for key, name in local.eval_role_name : key => "arn:aws:iam::${local.account_id}:role/${name}" }
  eval_policy_arn = { for key, name in local.eval_role_name : key => "arn:aws:iam::${local.account_id}:policy/${name}" }

  eval_job_arn = "arn:aws:bedrock:${local.region}:${local.account_id}:evaluation-job/*"

  # Any model, directly or through an inference profile
  eval_model_arns = [
    "arn:aws:bedrock:*::foundation-model/*",
    "arn:aws:bedrock:${local.region}:${local.account_id}:inference-profile/*",
  ]
}

# ##############################
# IAM: Trust policies
# ##############################
data "aws_iam_policy_document" "gh_eval_trust" {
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
      values   = ["${local.github_sub_prefix}:environment:eval"]
    }
  }
}

data "aws_iam_policy_document" "bedrock_eval_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["bedrock.amazonaws.com"]
    }

    # Only evaluation jobs in this account
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = [local.eval_job_arn]
    }
  }
}

# ##############################
# IAM Policy: gh-eval
# ##############################
data "aws_iam_policy_document" "gh_eval" {
  statement {
    sid       = "UseModels"
    actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream", "bedrock:GetInferenceProfile"]
    resources = local.eval_model_arns
  }

  statement {
    sid       = "CreateEvalJobs"
    actions   = ["bedrock:CreateEvaluationJob"]
    resources = concat([local.eval_job_arn], local.eval_model_arns)
  }

  statement {
    sid       = "ManageEvalJobs"
    actions   = ["bedrock:GetEvaluationJob", "bedrock:StopEvaluationJob"]
    resources = [local.eval_job_arn]
  }

  statement {
    sid       = "PassBedrockRole"
    actions   = ["iam:PassRole"]
    resources = [local.eval_role_arn["bedrock-eval"]]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["bedrock.amazonaws.com"]
    }
  }

  statement {
    sid       = "GetBucketLocation"
    actions   = ["s3:GetBucketLocation"]
    resources = [local.project_bucket_arn]
  }

  statement {
    sid       = "ListEvalFolder"
    actions   = ["s3:ListBucket"]
    resources = [local.project_bucket_arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["evaluation/*"]
    }
  }

  statement {
    sid       = "ReadWriteEvalObjects"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["${local.eval_folder_arn}/input/*", "${local.eval_folder_arn}/output/*"]
  }
}

# ##############################
# IAM Policy: bedrock-eval
# ##############################
data "aws_iam_policy_document" "bedrock_eval" {
  statement {
    sid = "UseModels"
    actions = [
      "bedrock:InvokeModel",
      "bedrock:InvokeModelWithResponseStream",
      "bedrock:GetInferenceProfile",
      "bedrock:CreateModelInvocationJob",
      "bedrock:StopModelInvocationJob",
    ]
    resources = local.eval_model_arns
  }

  statement {
    sid       = "ReadBucketInfo"
    actions   = ["s3:GetBucketLocation", "s3:ListBucketMultipartUploads"]
    resources = [local.project_bucket_arn]
  }

  statement {
    sid       = "ListEvalFolder"
    actions   = ["s3:ListBucket"]
    resources = [local.project_bucket_arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["evaluation/*"]
    }
  }

  statement {
    sid       = "ReadInput"
    actions   = ["s3:GetObject"]
    resources = ["${local.eval_folder_arn}/input/*"]
  }

  statement {
    sid       = "WriteOutput"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:AbortMultipartUpload"]
    resources = ["${local.eval_folder_arn}/output/*"]
  }
}

# ##############################
# IAM Roles
# ##############################
locals {
  eval_roles = {
    gh-eval = {
      description = "Role to run the model evaluation workflow for GitHub Actions."
      trust       = data.aws_iam_policy_document.gh_eval_trust.json
      policy      = data.aws_iam_policy_document.gh_eval.json
    }
    bedrock-eval = {
      description = "Service role for Bedrock model evaluation jobs."
      trust       = data.aws_iam_policy_document.bedrock_eval_trust.json
      policy      = data.aws_iam_policy_document.bedrock_eval.json
    }
  }
}

resource "aws_iam_role" "eval" {
  for_each = local.eval_roles

  name                 = local.eval_role_name[each.key]
  description          = each.value.description
  assume_role_policy   = each.value.trust
  max_session_duration = 3600
}

resource "aws_iam_policy" "eval" {
  for_each = local.eval_roles

  name        = local.eval_role_name[each.key]
  description = each.value.description
  policy      = each.value.policy
}

resource "aws_iam_role_policy_attachment" "eval" {
  for_each = local.eval_roles

  role       = aws_iam_role.eval[each.key].name
  policy_arn = aws_iam_policy.eval[each.key].arn
}

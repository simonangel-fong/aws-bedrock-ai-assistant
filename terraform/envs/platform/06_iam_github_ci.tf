# iam_github_ci.tf

data "aws_caller_identity" "current" {}

data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

locals {
  account_id       = data.aws_caller_identity.current.account_id
  state_bucket_arn = "arn:aws:s3:::${var.state_bucket_name}"

  ci_roles = {
    gh-platform = { root = "platform", description = "Role to manage platform level resources for GitHub Actions." }
    gh-dev      = { root = "dev", description = "Role to manage dev environment resources for GitHub Actions." }
  }

  role_name  = { for name, _ in local.ci_roles : name => "${local.project_name}-${name}" }
  role_arn   = { for name, _ in local.ci_roles : name => "arn:aws:iam::${local.account_id}:role/${local.role_name[name]}" }
  policy_arn = { for name, _ in local.ci_roles : name => "arn:aws:iam::${local.account_id}:policy/${local.role_name[name]}-*" }
  state_key  = { for name, role in local.ci_roles : name => "${local.project_name}/${role.root}/terraform.tfstate" }
}

# ##############################
# IAM: Trust policy
# ##############################
data "aws_iam_policy_document" "ci_trust" {
  for_each = local.ci_roles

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
      values   = ["${local.github_sub_prefix}:environment:${each.value.root}"]
    }
  }
}

# ##############################
# IAM Roles
# ##############################
resource "aws_iam_role" "ci" {
  for_each = local.ci_roles

  name                 = local.role_name[each.key]
  description          = each.value.description
  assume_role_policy   = data.aws_iam_policy_document.ci_trust[each.key].json
  max_session_duration = 3600
}

# ##############################
# ##############################
data "aws_iam_policy_document" "tf_remote_state" {
  for_each = local.ci_roles

  statement {
    sid       = "ListState"
    actions   = ["s3:ListBucket"]
    resources = [local.state_bucket_arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["${local.project_name}/${each.value.root}/*"]
    }
  }

  statement {
    sid       = "ReadWriteState"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["${local.state_bucket_arn}/${local.state_key[each.key]}"]
  }

  statement {
    sid       = "LockState"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.state_bucket_arn}/${local.state_key[each.key]}.tflock"]
  }
}

resource "aws_iam_policy" "tf_remote_state" {
  for_each = local.ci_roles

  name        = "${local.role_name[each.key]}-tf-remote-state"
  description = "Read and write the ${each.value.root} Terraform state in the remote bucket."
  policy      = data.aws_iam_policy_document.tf_remote_state[each.key].json
}

resource "aws_iam_role_policy_attachment" "tf_remote_state" {
  for_each = local.ci_roles

  role       = aws_iam_role.ci[each.key].name
  policy_arn = aws_iam_policy.tf_remote_state[each.key].arn
}

# ##############################
# IAM Policy: platform-iam-mngt (gh-platform only)
# ##############################
data "aws_iam_policy_document" "platform_iam_mngt" {
  statement {
    sid = "ReadCiRoles"
    actions = [
      "iam:GetRole",
      "iam:GetRolePolicy",
      "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies",
    ]
    resources = concat(values(local.role_arn), values(local.eval_role_arn), [local.cost_report_role_arn, local.plan_role_arn])
  }

  statement {
    sid       = "ReadCiPolicies"
    actions   = ["iam:GetPolicy", "iam:GetPolicyVersion", "iam:ListPolicyVersions"]
    resources = concat(values(local.policy_arn), values(local.eval_policy_arn), [local.plan_policy_arn])
  }

  statement {
    sid = "ReadBuckets"
    actions = [
      "s3:GetAccelerateConfiguration",
      "s3:GetBucket*",
      "s3:GetEncryptionConfiguration",
      "s3:GetLifecycleConfiguration",
      "s3:GetReplicationConfiguration",
      "s3:ListBucket",
      "s3:ListTagsForResource",
    ]
    resources = [local.project_bucket_arn, local.log_bucket_arn]
  }

  statement {
    sid = "ReadLogKey"
    actions = [
      "kms:DescribeKey",
      "kms:GetKeyPolicy",
      "kms:GetKeyRotationStatus",
      "kms:ListResourceTags",
    ]
    resources = [aws_kms_key.logs.arn]
  }

  statement {
    sid       = "ReadModelLogging"
    actions   = ["bedrock:GetModelInvocationLoggingConfiguration"]
    resources = ["*"]
  }

  statement {
    sid = "ReadAuditTrail"
    actions = [
      "cloudtrail:GetEventSelectors",
      "cloudtrail:GetInsightSelectors",
      "cloudtrail:GetTrail",
      "cloudtrail:GetTrailStatus",
      "cloudtrail:ListTags",
    ]
    resources = [local.audit_trail_arn]
  }

  statement {
    sid       = "ListTrails"
    actions   = ["cloudtrail:DescribeTrails"]
    resources = ["*"]
  }

  statement {
    sid       = "ReadAuditTables"
    actions   = ["glue:GetDatabase", "glue:GetTable", "glue:GetTags"]
    resources = concat(["arn:aws:glue:${local.region}:${local.account_id}:catalog"], local.audit_glue_arns)
  }

  statement {
    sid       = "ReadAuditQueries"
    actions   = ["athena:GetNamedQuery", "athena:GetWorkGroup", "athena:ListTagsForResource"]
    resources = [local.audit_workgroup_arn]
  }

  statement {
    sid       = "ListRegions"
    actions   = ["ec2:DescribeRegions"]
    resources = ["*"]
  }

  statement {
    sid       = "ReadCostCategories"
    actions   = ["ce:DescribeCostCategoryDefinition", "ce:ListTagsForResource"]
    resources = ["arn:aws:ce::${local.account_id}:costcategory/*"]
  }

  statement {
    sid       = "ReadCostDashboard"
    actions   = ["cloudformation:DescribeStacks", "cloudformation:GetTemplate"]
    resources = ["arn:aws:cloudformation:us-east-1:${local.account_id}:stack/${local.cost_dashboard_name}/*"]
  }

  statement {
    sid       = "ReadAlertTopic"
    actions   = ["sns:GetTopicAttributes", "sns:ListTagsForResource"]
    resources = ["arn:aws:sns:${local.region}:${local.account_id}:${local.alert_topic_name}"]
  }

  statement {
    sid       = "ReadBudget"
    actions   = ["budgets:ViewBudget", "budgets:ListTagsForResource"]
    resources = ["arn:aws:budgets::${local.account_id}:budget/${local.project_budget_name}"]
  }

  statement {
    sid       = "ListCostTags"
    actions   = ["ce:ListCostAllocationTags"]
    resources = ["*"]
  }

  statement {
    sid       = "ListKeyAliases"
    actions   = ["kms:ListAliases"]
    resources = ["*"]
  }

  statement {
    sid = "ManageDevRole"
    actions = [
      "iam:CreateRole",
      "iam:DeleteRole",
      "iam:UpdateRole",
      "iam:UpdateRoleDescription",
      "iam:UpdateAssumeRolePolicy",
      "iam:TagRole",
      "iam:UntagRole",
      "iam:ListInstanceProfilesForRole",
    ]
    resources = [local.role_arn["gh-dev"]]
  }

  statement {
    sid = "ManageDevPolicies"
    actions = [
      "iam:CreatePolicy",
      "iam:DeletePolicy",
      "iam:CreatePolicyVersion",
      "iam:DeletePolicyVersion",
      "iam:TagPolicy",
      "iam:UntagPolicy",
    ]
    resources = [local.policy_arn["gh-dev"]]
  }

  statement {
    sid       = "AttachDevPolicies"
    actions   = ["iam:AttachRolePolicy", "iam:DetachRolePolicy"]
    resources = [local.role_arn["gh-dev"]]

    condition {
      test     = "ArnLike"
      variable = "iam:PolicyARN"
      values   = [local.policy_arn["gh-dev"]]
    }
  }

  statement {
    sid       = "ReadOidcProvider"
    actions   = ["iam:GetOpenIDConnectProvider"]
    resources = [data.aws_iam_openid_connect_provider.github.arn]
  }

  statement {
    sid       = "ListOidcProviders"
    actions   = ["iam:ListOpenIDConnectProviders"]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "platform_iam_mngt" {
  name        = "${local.role_name["gh-platform"]}-iam-mngt"
  description = "Manage the gh-dev role and its policies. Read-only on gh-platform."
  policy      = data.aws_iam_policy_document.platform_iam_mngt.json
}

resource "aws_iam_role_policy_attachment" "platform_iam_mngt" {
  role       = aws_iam_role.ci["gh-platform"].name
  policy_arn = aws_iam_policy.platform_iam_mngt.arn
}

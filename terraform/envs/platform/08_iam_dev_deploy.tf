# iam_dev_deploy.tf

locals {
  dev_prefix = "${local.project_name}-dev"

  dev_role_arn     = "arn:aws:iam::${local.account_id}:role/${local.dev_prefix}-*"
  dev_policy_arn   = "arn:aws:iam::${local.account_id}:policy/${local.dev_prefix}-*"
  dev_boundary_arn = "arn:aws:iam::${local.account_id}:policy/${local.role_name["gh-dev"]}-boundary"

  dev_bucket_arns = ["arn:aws:s3:::${local.dev_prefix}-*", "arn:aws:s3:::${local.dev_prefix}-*/*"]
  model_regions   = ["ca-central-1", "ca-west-1"]
}

# ##############################
# Guardrails: shared by the deploy policy and the boundary
# ##############################
data "aws_iam_policy_document" "dev_guardrails" {
  # Without this, a resource of another project could be changed or tagged as this project.
  statement {
    sid       = "DenyOtherProjects"
    effect    = "Deny"
    actions   = ["*"]
    resources = ["*"]

    condition {
      test     = "Null"
      variable = "aws:ResourceTag/Project"
      values   = ["false"]
    }

    condition {
      test     = "StringNotEquals"
      variable = "aws:ResourceTag/Project"
      values   = [local.project_name]
    }
  }

  # Buckets have no reliable tag check: limit by name. Also keeps out the project bucket and platform state.
  statement {
    sid     = "DenyOtherBuckets"
    effect  = "Deny"
    actions = ["s3:*"]
    not_resources = concat(local.dev_bucket_arns, [
      local.state_bucket_arn,
      "${local.state_bucket_arn}/${local.state_key["gh-dev"]}",
      "${local.state_bucket_arn}/${local.state_key["gh-dev"]}.tflock",
    ])
  }

  # One per account and region: managed by the platform root.
  statement {
    sid    = "DenyModelLoggingSettings"
    effect = "Deny"
    actions = [
      "bedrock:PutModelInvocationLoggingConfiguration",
      "bedrock:DeleteModelInvocationLoggingConfiguration",
    ]
    resources = ["*"]
  }

  statement {
    sid       = "DenyApiGatewayAccountSettings"
    effect    = "Deny"
    actions   = ["apigateway:PATCH"]
    resources = ["arn:aws:apigateway:*::/account"]
  }

  # Data residency: models are only called in Canada.
  statement {
    sid       = "DenyModelsOutsideCanada"
    effect    = "Deny"
    actions   = ["bedrock:InvokeModel*", "bedrock:Converse*"]
    resources = ["*"]

    condition {
      test     = "StringNotEquals"
      variable = "aws:RequestedRegion"
      values   = local.model_regions
    }
  }
}

# ##############################
# IAM Policy: deploy (everything but IAM)
# ##############################
data "aws_iam_policy_document" "dev_deploy" {
  # checkov:skip=CKV_AWS_356:Broad on purpose for dev, limited by the guardrails
  # checkov:skip=CKV_AWS_107:Broad on purpose for dev, IAM is excluded
  # checkov:skip=CKV_AWS_108:Broad on purpose for dev, S3 limited to dev buckets by the guardrails
  # checkov:skip=CKV_AWS_109:Broad on purpose for dev, other projects' resources denied by the guardrails
  # checkov:skip=CKV_AWS_110:IAM is excluded, roles are capped by the boundary
  # checkov:skip=CKV_AWS_111:Broad on purpose for dev, limited by the guardrails
  source_policy_documents = [data.aws_iam_policy_document.dev_guardrails.json]

  statement {
    sid         = "AllServicesExceptIam"
    not_actions = ["iam:*", "organizations:*", "account:*"]
    resources   = ["*"]
  }
}

# ##############################
# IAM Policy: deploy-iam (dev roles and policies only)
# ##############################
data "aws_iam_policy_document" "dev_deploy_iam" {
  statement {
    sid       = "ReadIam"
    actions   = ["iam:Get*", "iam:List*"]
    resources = [local.dev_role_arn, local.dev_policy_arn, "arn:aws:iam::aws:policy/*"]
  }

  # A role can only be created or given permissions while the boundary is on it.
  # There is no permission to remove the boundary.
  statement {
    sid = "WriteRolesWithBoundary"
    actions = [
      "iam:CreateRole", "iam:PutRolePermissionsBoundary",
      "iam:PutRolePolicy", "iam:DeleteRolePolicy",
      "iam:AttachRolePolicy", "iam:DetachRolePolicy",
    ]
    resources = [local.dev_role_arn]

    condition {
      test     = "StringEquals"
      variable = "iam:PermissionsBoundary"
      values   = [local.dev_boundary_arn]
    }
  }

  statement {
    sid = "MaintainRoles"
    actions = [
      "iam:DeleteRole", "iam:UpdateRole", "iam:UpdateRoleDescription",
      "iam:UpdateAssumeRolePolicy", "iam:TagRole", "iam:UntagRole",
    ]
    resources = [local.dev_role_arn]
  }

  statement {
    sid = "ManagePolicies"
    actions = [
      "iam:CreatePolicy", "iam:DeletePolicy",
      "iam:CreatePolicyVersion", "iam:DeletePolicyVersion", "iam:SetDefaultPolicyVersion",
      "iam:TagPolicy", "iam:UntagPolicy",
    ]
    resources = [local.dev_policy_arn]
  }

  statement {
    sid       = "PassRoles"
    actions   = ["iam:PassRole"]
    resources = [local.dev_role_arn]
  }

  # Some services create their own role the first time they are used.
  statement {
    sid       = "ServiceLinkedRoles"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["arn:aws:iam::${local.account_id}:role/aws-service-role/*"]
  }
}

resource "aws_iam_policy" "dev_deploy" {
  for_each = {
    deploy     = { description = "Deploy the dev environment: all services except IAM.", json = data.aws_iam_policy_document.dev_deploy.minified_json }
    deploy-iam = { description = "Manage dev roles, within the boundary.", json = data.aws_iam_policy_document.dev_deploy_iam.minified_json }
  }

  name        = "${local.role_name["gh-dev"]}-${each.key}"
  description = each.value.description
  policy      = each.value.json
}

resource "aws_iam_role_policy_attachment" "dev_deploy" {
  for_each = aws_iam_policy.dev_deploy

  role       = aws_iam_role.ci["gh-dev"].name
  policy_arn = each.value.arn
}

# ##############################
# Permissions boundary: the most a role created by gh-dev can ever do
# ##############################
data "aws_iam_policy_document" "dev_boundary" {
  # checkov:skip=CKV_AWS_356:Broad on purpose for dev, limited by the guardrails
  # checkov:skip=CKV_AWS_107:Broad on purpose for dev, IAM is excluded
  # checkov:skip=CKV_AWS_108:Broad on purpose for dev, S3 limited to dev buckets by the guardrails
  # checkov:skip=CKV_AWS_109:Broad on purpose for dev, other projects' resources denied by the guardrails
  # checkov:skip=CKV_AWS_110:IAM is excluded, roles are capped by the boundary
  # checkov:skip=CKV_AWS_111:Broad on purpose for dev, limited by the guardrails
  source_policy_documents = [data.aws_iam_policy_document.dev_guardrails.json]

  statement {
    sid         = "AllServicesExceptIam"
    not_actions = ["iam:*", "organizations:*", "account:*"]
    resources   = ["*"]
  }
}

resource "aws_iam_policy" "dev_boundary" {
  name        = "${local.role_name["gh-dev"]}-boundary"
  description = "Permissions boundary for roles created in the dev environment."
  policy      = data.aws_iam_policy_document.dev_boundary.json
}

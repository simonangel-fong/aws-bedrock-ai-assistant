# iam_dev_deploy.tf
#
# What gh-dev may deploy in the dev environment. The account is shared with other projects:
#
#   named resources    limited to the prefix <project>-dev-
#   generated IDs      limited to the tags Project and Environment, set by the dev root on everything
#                      (CloudFront access controls and header policies have neither)
#   IAM roles          prefix, and only with the permissions boundary below
#
# Applied by gh-platform, so dev can't widen its own permissions.

locals {
  dev_region = local.region
  dev_prefix = "${local.project_name}-dev"
  # S3 Vectors reserves names that start with "aws-".
  dev_vector_prefix = "${trimprefix(local.project_name, "aws-")}-dev"

  dev_role_arn     = "arn:aws:iam::${local.account_id}:role/${local.dev_prefix}-*"
  dev_boundary_arn = "arn:aws:iam::${local.account_id}:policy/${local.role_name["gh-dev"]}-boundary"

  dev_tags = { Project = local.project_name, Environment = "dev" }

  dev_arns = {
    s3        = ["arn:aws:s3:::${local.dev_prefix}-*"]
    vectors   = ["arn:aws:s3vectors:${local.dev_region}:${local.account_id}:bucket/${local.dev_vector_prefix}-*"]
    table     = ["arn:aws:dynamodb:${local.dev_region}:${local.account_id}:table/${local.dev_prefix}-*"]
    function  = ["arn:aws:lambda:${local.dev_region}:${local.account_id}:function:${local.dev_prefix}-*"]
    log_group = ["arn:aws:logs:${local.dev_region}:${local.account_id}:log-group:/aws/lambda/${local.dev_prefix}-*"]
  }

  # Resources with generated IDs: { create = needs the tags in the request, manage = needs them on the resource }
  dev_tagged = {
    KnowledgeBase = {
      resources = ["arn:aws:bedrock:${local.dev_region}:${local.account_id}:knowledge-base/*"]
      create    = ["bedrock:CreateKnowledgeBase", "bedrock:TagResource"]
      manage = [
        "bedrock:GetKnowledgeBase", "bedrock:UpdateKnowledgeBase", "bedrock:DeleteKnowledgeBase",
        "bedrock:CreateDataSource", "bedrock:GetDataSource", "bedrock:UpdateDataSource", "bedrock:DeleteDataSource",
        "bedrock:StartIngestionJob", "bedrock:GetIngestionJob", "bedrock:ListIngestionJobs",
        "bedrock:ListTagsForResource", "bedrock:TagResource", "bedrock:UntagResource",
      ]
    }
    # No user management: users are created by an admin.
    UserPool = {
      resources = ["arn:aws:cognito-idp:${local.dev_region}:${local.account_id}:userpool/*"]
      create    = ["cognito-idp:CreateUserPool", "cognito-idp:TagResource"]
      manage = [
        "cognito-idp:*UserPool*",
        "cognito-idp:CreateGroup", "cognito-idp:GetGroup", "cognito-idp:UpdateGroup", "cognito-idp:DeleteGroup",
        "cognito-idp:*ManagedLoginBranding*",
        "cognito-idp:ListTagsForResource", "cognito-idp:TagResource", "cognito-idp:UntagResource",
      ]
    }
    Distribution = {
      resources = ["arn:aws:cloudfront::${local.account_id}:distribution/*"]
      create    = ["cloudfront:CreateDistribution", "cloudfront:TagResource"]
      manage = [
        "cloudfront:GetDistribution", "cloudfront:GetDistributionConfig",
        "cloudfront:UpdateDistribution", "cloudfront:DeleteDistribution",
        "cloudfront:ListTagsForResource", "cloudfront:TagResource", "cloudfront:UntagResource",
      ]
    }
  }
}

# ##############################
# IAM Policy: deploy
# ##############################
data "aws_iam_policy_document" "dev_deploy" {
  # checkov:skip=CKV_AWS_356:Only read-only lookups use "*", they do not support resource limits
  statement {
    sid     = "NamedResources"
    actions = ["s3:*", "s3vectors:*", "dynamodb:*", "lambda:*", "logs:*"]
    resources = flatten([
      for arns in values(local.dev_arns) : [for arn in arns : [arn, "${arn}/*"]]
    ])
  }

  dynamic "statement" {
    for_each = local.dev_tagged

    content {
      sid       = "Create${statement.key}"
      actions   = statement.value.create
      resources = statement.value.resources

      dynamic "condition" {
        for_each = local.dev_tags

        content {
          test     = "StringEquals"
          variable = "aws:RequestTag/${condition.key}"
          values   = [condition.value]
        }
      }
    }
  }

  dynamic "statement" {
    for_each = local.dev_tagged

    content {
      sid       = "Manage${statement.key}"
      actions   = statement.value.manage
      resources = statement.value.resources

      dynamic "condition" {
        for_each = local.dev_tags

        content {
          test     = "StringEquals"
          variable = "aws:ResourceTag/${condition.key}"
          values   = [condition.value]
        }
      }
    }
  }

  # These have no tags or names in their ARN.
  statement {
    sid = "ManageCloudFrontPolicies"
    actions = [
      "cloudfront:CreateOriginAccessControl", "cloudfront:GetOriginAccessControl",
      "cloudfront:UpdateOriginAccessControl", "cloudfront:DeleteOriginAccessControl",
      "cloudfront:CreateResponseHeadersPolicy", "cloudfront:GetResponseHeadersPolicy",
      "cloudfront:UpdateResponseHeadersPolicy", "cloudfront:DeleteResponseHeadersPolicy",
    ]
    resources = [
      "arn:aws:cloudfront::${local.account_id}:origin-access-control/*",
      "arn:aws:cloudfront::${local.account_id}:response-headers-policy/*",
    ]
  }

  # Read-only. These actions don't support resource limits.
  statement {
    sid = "Lookup"
    actions = [
      "cloudfront:ListCachePolicies", "cloudfront:GetCachePolicy",
      "cloudfront:ListOriginRequestPolicies", "cloudfront:GetOriginRequestPolicy",
      "cognito-idp:DescribeUserPoolDomain",
      "logs:DescribeLogGroups",
    ]
    resources = ["*"]
  }
}

# ##############################
# IAM Policy: deploy-api
# ##############################
data "aws_iam_policy_document" "dev_deploy_api" {
  statement {
    sid       = "CreateApi"
    actions   = ["apigateway:POST"]
    resources = ["arn:aws:apigateway:${local.dev_region}::/restapis"]

    dynamic "condition" {
      for_each = local.dev_tags

      content {
        test     = "StringEquals"
        variable = "aws:RequestTag/${condition.key}"
        values   = [condition.value]
      }
    }
  }

  statement {
    sid       = "ManageApi"
    actions   = ["apigateway:GET", "apigateway:POST", "apigateway:PUT", "apigateway:PATCH", "apigateway:DELETE"]
    resources = ["arn:aws:apigateway:${local.dev_region}::/restapis/*"]

    dynamic "condition" {
      for_each = local.dev_tags

      content {
        test     = "StringEquals"
        variable = "aws:ResourceTag/${condition.key}"
        values   = [condition.value]
      }
    }
  }

  # After a delete, Terraform checks that the resource is gone. By then it has no tags.
  # Tagged resources of other projects are still denied below.
  statement {
    sid = "ConfirmDeleted"
    actions = [
      "apigateway:GET",
      "bedrock:GetKnowledgeBase", "bedrock:GetDataSource",
      "cloudfront:GetDistribution",
      "cognito-idp:DescribeUserPool",
    ]
    resources = concat(
      ["arn:aws:apigateway:${local.dev_region}::/restapis/*"],
      flatten([for service in values(local.dev_tagged) : service.resources]),
    )

    condition {
      test     = "Null"
      variable = "aws:ResourceTag/Project"
      values   = ["true"]
    }
  }

  # Tags are set through a separate path, which holds the encoded ARN of the API.
  statement {
    sid       = "TagApi"
    actions   = ["apigateway:GET", "apigateway:PUT", "apigateway:DELETE"]
    resources = ["arn:aws:apigateway:${local.dev_region}::/tags/arn%3Aaws%3Aapigateway%3A${local.dev_region}%3A%3A%2Frestapis%2F*"]
  }

  # Without this, a resource of another project could be tagged as dev and then managed.
  statement {
    sid       = "DenyOtherProjects"
    effect    = "Deny"
    actions   = ["apigateway:*", "bedrock:*", "cloudfront:*", "cognito-idp:*"]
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
}

# ##############################
# IAM Policy: deploy-iam
# ##############################
data "aws_iam_policy_document" "dev_deploy_iam" {
  statement {
    sid = "ReadRoles"
    actions = [
      "iam:GetRole", "iam:GetRolePolicy", "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole",
    ]
    resources = [local.dev_role_arn]
  }

  # A role can only be created or given permissions while the boundary is on it.
  # There is no permission to remove the boundary.
  statement {
    sid       = "WriteRolesWithBoundary"
    actions   = ["iam:CreateRole", "iam:PutRolePolicy", "iam:PutRolePermissionsBoundary"]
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
      "iam:DeleteRole", "iam:DeleteRolePolicy", "iam:UpdateRole", "iam:UpdateRoleDescription",
      "iam:UpdateAssumeRolePolicy", "iam:TagRole", "iam:UntagRole",
    ]
    resources = [local.dev_role_arn]
  }

  statement {
    sid       = "PassRoles"
    actions   = ["iam:PassRole"]
    resources = [local.dev_role_arn]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["bedrock.amazonaws.com", "lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_policy" "dev_deploy" {
  for_each = {
    deploy     = { description = "Deploy the dev environment.", json = data.aws_iam_policy_document.dev_deploy.minified_json }
    deploy-api = { description = "Deploy the dev API.", json = data.aws_iam_policy_document.dev_deploy_api.minified_json }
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
  statement {
    sid       = "UseModelsInCanada"
    actions   = ["bedrock:InvokeModel", "bedrock:Retrieve"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = ["ca-central-1", "ca-west-1"]
    }
  }

  statement {
    sid = "UseDevData"
    actions = [
      "dynamodb:Query", "dynamodb:PutItem",
      "s3:GetObject", "s3:ListBucket",
      "s3vectors:GetIndex", "s3vectors:QueryVectors", "s3vectors:GetVectors",
      "s3vectors:PutVectors", "s3vectors:DeleteVectors",
      "logs:CreateLogStream", "logs:PutLogEvents",
    ]
    resources = flatten([
      for arns in values(local.dev_arns) : [for arn in arns : [arn, "${arn}/*"]]
    ])
  }
}

resource "aws_iam_policy" "dev_boundary" {
  name        = "${local.role_name["gh-dev"]}-boundary"
  description = "Permissions boundary for roles created in the dev environment."
  policy      = data.aws_iam_policy_document.dev_boundary.json
}

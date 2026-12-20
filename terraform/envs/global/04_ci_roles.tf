# CI roles assumed by GitHub Actions through the account's existing OIDC provider.
#
#   gh-plan    pull requests            read-only: dev and global state, CI role definitions
#   gh-deploy  `dev` environment        dev state (deploy permissions added when dev gets resources)
#   gh-global  `global` environment     manages gh-plan, gh-deploy and global state. Not itself:
#                                       changes to gh-global are applied locally (break-glass)
#
# GitHub environments restrict `dev` and `global` to master; `global` also requires approval.

data "aws_caller_identity" "current" {}

data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

locals {
  account_id       = data.aws_caller_identity.current.account_id
  state_bucket_arn = "arn:aws:s3:::${var.state_bucket_name}"
  state_prefix     = { for root in ["global", "dev"] : root => "${local.project_name}/${root}/" }

  ci_roles = {
    gh-global = { sub = "environment:global", description = "Role for GitHub Actions to terraform apply for global (CI roles)" }
    gh-plan   = { sub = "pull_request", description = "Role for GitHub Actions to terraform plan on pull requests (read-only)" }
    gh-deploy = { sub = "environment:dev", description = "Role for GitHub Actions to terraform apply for dev" }
  }

  role_arn = { for name, _ in local.ci_roles : name => "arn:aws:iam::${local.account_id}:role/${local.project_name}-${name}" }
}

# Trust policy
data "aws_iam_policy_document" "ci_trust" {
  # loop each roles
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
      values   = ["repo:${local.github_repository}:${each.value.sub}"]
    }
  }
}

# IAM role: ci 
resource "aws_iam_role" "ci" {
  for_each = local.ci_roles

  name                 = "${local.project_name}-${each.key}"
  description          = each.value.description
  assume_role_policy   = data.aws_iam_policy_document.ci_trust[each.key].json
  max_session_duration = 3600
}

# IAM policy: gh-plan
data "aws_iam_policy_document" "gh_plan" {
  statement {
    sid       = "ListState"
    actions   = ["s3:ListBucket"]
    resources = [local.state_bucket_arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = [for p in values(local.state_prefix) : "${p}*"]
    }
  }

  statement {
    sid       = "ReadState"
    actions   = ["s3:GetObject"]
    resources = [for p in values(local.state_prefix) : "${local.state_bucket_arn}/${p}*"]
  }

  # Refresh of the global root during plan.
  statement {
    sid       = "ReadCiRoles"
    actions   = ["iam:GetRole", "iam:GetRolePolicy", "iam:ListRolePolicies", "iam:ListAttachedRolePolicies"]
    resources = values(local.role_arn)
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

resource "aws_iam_role_policy" "gh_plan" {
  name   = "plan-read-only"
  role   = aws_iam_role.ci["gh-plan"].id
  policy = data.aws_iam_policy_document.gh_plan.json
}

# IAM: gh-deploy
data "aws_iam_policy_document" "gh_deploy" {
  statement {
    sid       = "ListDevState"
    actions   = ["s3:ListBucket"]
    resources = [local.state_bucket_arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["${local.state_prefix["dev"]}*"]
    }
  }

  # State file and its lock file (use_lockfile).
  statement {
    sid       = "ReadWriteDevState"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.state_bucket_arn}/${local.state_prefix["dev"]}*"]
  }
}

resource "aws_iam_role_policy" "gh_deploy" {
  name   = "dev-state-read-write"
  role   = aws_iam_role.ci["gh-deploy"].id
  policy = data.aws_iam_policy_document.gh_deploy.json
}

# IAM policy: gh_global
data "aws_iam_policy_document" "gh_global" {
  statement {
    sid       = "ListGlobalState"
    actions   = ["s3:ListBucket"]
    resources = [local.state_bucket_arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["${local.state_prefix["global"]}*"]
    }
  }

  statement {
    sid       = "ReadWriteGlobalState"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.state_bucket_arn}/${local.state_prefix["global"]}*"]
  }

  # Full lifecycle of gh-plan and gh-deploy only.
  statement {
    sid = "ManageOtherCiRoles"
    actions = [
      "iam:CreateRole",
      "iam:DeleteRole",
      "iam:GetRole",
      "iam:UpdateRole",
      "iam:UpdateRoleDescription",
      "iam:UpdateAssumeRolePolicy",
      "iam:TagRole",
      "iam:UntagRole",
      "iam:PutRolePolicy",
      "iam:GetRolePolicy",
      "iam:DeleteRolePolicy",
      "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfilesForRole",
    ]
    resources = [local.role_arn["gh-plan"], local.role_arn["gh-deploy"]]
  }

  # Read-only on itself, so plan can refresh it. Changes to gh-global are applied locally.
  statement {
    sid       = "ReadSelf"
    actions   = ["iam:GetRole", "iam:GetRolePolicy", "iam:ListRolePolicies", "iam:ListAttachedRolePolicies"]
    resources = [local.role_arn["gh-global"]]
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

resource "aws_iam_role_policy" "gh_global" {
  name   = "manage-ci-roles"
  role   = aws_iam_role.ci["gh-global"].id
  policy = data.aws_iam_policy_document.gh_global.json
}

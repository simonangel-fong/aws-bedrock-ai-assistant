locals {
  # ##############################
  # project level
  # ##############################
  project_name      = "aws-bedrock-ai-assistant"
  github_repository = "simonangel-fong/aws-bedrock-ai-assistant"
  region            = "ca-central-1"
  env               = "dev"

  # Upper limit for the roles in this root, managed by the platform root. CI can't create a role without it.
  permissions_boundary = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/${local.project_name}-gh-dev-boundary"

  # CI permissions depend on the Project and Environment tags.
  default_tags = {
    Project     = local.project_name
    Environment = local.env
    ManagedBy   = "terraform"
    Repo        = local.github_repository
  }
}

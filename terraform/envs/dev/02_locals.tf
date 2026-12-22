locals {
  # ##############################
  # project level
  # ##############################
  project_name      = "aws-bedrock-ai-assistant"
  github_repository = "simonangel-fong/aws-bedrock-ai-assistant"
  region            = "ca-central-1"
  env               = "dev"

  permissions_boundary = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/${local.project_name}-gh-dev-boundary"

  default_tags = {
    Project     = local.project_name
    Environment = local.env
    ManagedBy   = "terraform"
    Repo        = local.github_repository
  }
}

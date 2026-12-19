locals {
  # ##############################
  # project level
  # ##############################
  project_name      = "aws-bedrock-ai-assistant"
  github_repository = "simonangel-fong/aws-bedrock-ai-assistant"
  region            = "ca-central-1"
  env               = "global"

  default_tags = {
    Project     = local.project_name
    Environment = local.env
    ManagedBy   = "terraform"
    Repo        = local.github_repository
  }
}

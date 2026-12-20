locals {
  # ##############################
  # project level
  # ##############################
  project_name = "aws-bedrock-ai-assistant"
  region       = "ca-central-1"
  env          = "platform"

  default_tags = {
    Project     = local.project_name
    Environment = local.env
    ManagedBy   = "terraform"
    Repo        = local.github_repository
  }

  # ##############################
  # GitHub OIDC
  # OIDC subject prefix issued by GitHub for this repo: repo:<owner>@<owner_id>/<repo>@<repo_id>
  # ##############################
  github_repository = "simonangel-fong/aws-bedrock-ai-assistant"
  github_owner      = split("/", local.github_repository)[0]
  github_repo       = split("/", local.github_repository)[1]
  github_sub_prefix = "repo:${local.github_owner}@${var.github_owner_id}/${local.github_repo}@${var.github_repo_id}"

}

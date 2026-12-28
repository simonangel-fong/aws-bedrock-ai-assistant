locals {
  # ##############################
  # project level
  # ##############################
  project_name      = "aws-bedrock-ai-assistant"
  github_repository = "simonangel-fong/aws-bedrock-ai-assistant"
  region            = "ca-central-1"
  env               = "dev"
  account_id        = data.aws_caller_identity.current.account_id
  default_tags = {
    Project     = local.project_name
    Environment = local.env
    ManagedBy   = "terraform"
    Repo        = local.github_repository
  }

  name_prefix          = "${local.project_name}-${local.env}"
  permissions_boundary = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/${local.project_name}-gh-dev-boundary"

  # ##############################
  # S3 bucket
  # ##############################
  s3_dir_runbooks = "${path.root}/../../../sample-data/runbooks"

  # ##############################
  # Bedrock
  # ##############################
  bedrock_model_id_chat         = "ca.anthropic.claude-haiku-5-5"
  bedrock_model_regions         = ["ca-central-1", "ca-west-1"]
  bedrock_inference_profile_arn = "arn:aws:bedrock:${local.region}:${local.account_id}:inference-profile/${local.bedrock_model_id_chat}"


  # ##############################
  # KMS
  # ##############################
  log_key_alias = "alias/${local.project_name}-logs"

  # ##############################
  # Lambda functions
  # ##############################
  lambda_chat_dir  = "${path.root}/../../../app/chat"
  lambda_chat_name = "${local.name_prefix}-chat"

  # ##############################
  # API Gateways
  # ##############################
  api_gtw_name = "${local.name_prefix}-api"

  # ##############################
  # Cloudflare
  # ##############################
  web_domain = "assistant.arguswatcher.net"

  # ##############################
  # Web files
  # ##############################
  web_dir       = "${path.root}/../../../web"
  web_url       = "https://${local.web_domain}/"
  web_login_url = "https://${aws_cognito_user_pool_domain.main.domain}.auth.${local.region}.amazoncognito.com"
  web_content_types = {
    css  = "text/css"
    html = "text/html; charset=utf-8"
    js   = "text/javascript"
    svg  = "image/svg+xml"
  }
}

data "aws_kms_alias" "logs" {
  name = local.log_key_alias
}

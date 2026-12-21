# cognito.tf
#
# Login: Cognito managed login page, with an authenticator app (TOTP) as second factor.
# Users are created by an admin (docs/terraform.md), not by Terraform: passwords would end up in the state.

resource "aws_cognito_user_pool" "main" {
  name                = local.name_prefix
  user_pool_tier      = "ESSENTIALS" # needed for the managed login page
  mfa_configuration   = "ON"
  deletion_protection = "INACTIVE" # dev is destroyable

  software_token_mfa_configuration {
    enabled = true
  }

  username_configuration {
    case_sensitive = false
  }

  admin_create_user_config {
    allow_admin_create_user_only = true
  }

  # No email or phone is collected, so an admin resets forgotten passwords.
  account_recovery_setting {
    recovery_mechanism {
      name     = "admin_only"
      priority = 1
    }
  }

  password_policy {
    minimum_length                   = 14
    require_lowercase                = true
    require_uppercase                = true
    require_numbers                  = true
    require_symbols                  = true
    temporary_password_validity_days = 7
  }
}

# The chat backend only accepts users in this group.
resource "aws_cognito_user_group" "devops" {
  name         = "devops"
  description  = "Can use the DevOps assistant."
  user_pool_id = aws_cognito_user_pool.main.id
}

# ##############################
# Web client: authorization code + PKCE, no secret (runs in the browser)
# ##############################
resource "aws_cognito_user_pool_client" "web" {
  name            = "web"
  user_pool_id    = aws_cognito_user_pool.main.id
  generate_secret = false

  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid"]
  supported_identity_providers         = ["COGNITO"]
  callback_urls                        = local.web_urls
  logout_urls                          = local.web_urls

  # The admin flow needs AWS credentials. It is for automated tests, not for the UI.
  explicit_auth_flows           = ["ALLOW_REFRESH_TOKEN_AUTH", "ALLOW_ADMIN_USER_PASSWORD_AUTH"]
  prevent_user_existence_errors = "ENABLED"
  enable_token_revocation       = true

  access_token_validity  = 15
  id_token_validity      = 15
  refresh_token_validity = 8

  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "hours"
  }
}

locals {
  # Local UI development. The CloudFront address is added with the UI.
  web_urls = ["http://localhost:8080/"]
}

# ##############################
# Login page
# ##############################
resource "aws_cognito_user_pool_domain" "main" {
  # Cognito refuses domains that contain "aws".
  domain                = trimprefix(local.name_prefix, "aws-")
  user_pool_id          = aws_cognito_user_pool.main.id
  managed_login_version = 2
}

resource "aws_cognito_managed_login_branding" "web" {
  client_id                   = aws_cognito_user_pool_client.web.id
  user_pool_id                = aws_cognito_user_pool.main.id
  use_cognito_provided_values = true
}

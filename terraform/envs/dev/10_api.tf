# api.tf
#
# Chat API: POST /chat, for signed-in users. The Lambda checks the group.
# Send the Cognito ID token in the Authorization header.
#
# No CORS: the UI and the API will share one CloudFront address.

resource "aws_api_gateway_rest_api" "main" {
  # checkov:skip=CKV_AWS_237:Brief downtime is fine in dev if the API is replaced
  name        = "${local.name_prefix}-api"
  description = "DevOps assistant API."

  endpoint_configuration {
    types = ["REGIONAL"]
  }
}

resource "aws_api_gateway_authorizer" "cognito" {
  name          = "cognito"
  type          = "COGNITO_USER_POOLS"
  rest_api_id   = aws_api_gateway_rest_api.main.id
  provider_arns = [aws_cognito_user_pool.main.arn]
}

resource "aws_api_gateway_resource" "chat" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_rest_api.main.root_resource_id
  path_part   = "chat"
}

resource "aws_api_gateway_method" "chat" {
  # checkov:skip=CKV2_AWS_53:The Lambda validates the request
  rest_api_id   = aws_api_gateway_rest_api.main.id
  resource_id   = aws_api_gateway_resource.chat.id
  http_method   = "POST"
  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.cognito.id
}

resource "aws_api_gateway_integration" "chat" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.chat.id
  http_method             = aws_api_gateway_method.chat.http_method
  type                    = "AWS_PROXY"
  integration_http_method = "POST"
  uri                     = aws_lambda_function.chat.invoke_arn
}

resource "aws_lambda_permission" "api" {
  statement_id  = "AllowApiGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.chat.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.main.execution_arn}/*/POST/chat"
}

# Errors raised by API Gateway itself, in the same format as the Lambda: {"error": "..."}
resource "aws_api_gateway_gateway_response" "error" {
  for_each = toset(["DEFAULT_4XX", "DEFAULT_5XX"])

  rest_api_id   = aws_api_gateway_rest_api.main.id
  response_type = each.value

  response_templates = {
    "application/json" = "{\"error\": $context.error.messageString}"
  }

  response_parameters = {
    "gatewayresponse.header.Cache-Control" = "'no-store'"
  }
}

# ##############################
# Stage
# ##############################
resource "aws_api_gateway_deployment" "main" {
  rest_api_id = aws_api_gateway_rest_api.main.id

  # A deployment is a snapshot: make a new one whenever the API changes.
  # Only settings from this file: whole resources include values that change after they are created.
  triggers = {
    redeploy = sha1(jsonencode([
      aws_api_gateway_authorizer.cognito.id,
      aws_api_gateway_authorizer.cognito.provider_arns,
      aws_api_gateway_resource.chat.id,
      aws_api_gateway_method.chat.http_method,
      aws_api_gateway_method.chat.authorization,
      aws_api_gateway_method.chat.authorizer_id,
      aws_api_gateway_integration.chat.type,
      aws_api_gateway_integration.chat.uri,
      [for r in aws_api_gateway_gateway_response.error : [r.response_templates, r.response_parameters]],
    ]))
  }

  # References above don't cover every setting, so wait for all of them.
  depends_on = [
    aws_api_gateway_integration.chat,
    aws_api_gateway_gateway_response.error,
  ]

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_stage" "main" {
  # checkov:skip=CKV_AWS_73:Tracing belongs to the logging phase
  # checkov:skip=CKV_AWS_76:Access logs belong to the logging phase (account-wide role, shared with other projects)
  # checkov:skip=CKV_AWS_120:Chat answers must not be cached
  # checkov:skip=CKV2_AWS_4:Access logs belong to the logging phase
  # checkov:skip=CKV2_AWS_29:WAF not needed for dev, the API requires sign-in
  # checkov:skip=CKV2_AWS_51:Users authenticate with Cognito, not client certificates
  rest_api_id   = aws_api_gateway_rest_api.main.id
  deployment_id = aws_api_gateway_deployment.main.id
  stage_name    = "api"
}

# Shared by all users. Protects the model quota and the cost.
resource "aws_api_gateway_method_settings" "all" {
  # checkov:skip=CKV_AWS_225:Chat answers must not be cached
  # checkov:skip=CKV_AWS_308:Chat answers must not be cached
  rest_api_id = aws_api_gateway_rest_api.main.id
  stage_name  = aws_api_gateway_stage.main.stage_name
  method_path = "*/*"

  settings {
    throttling_rate_limit  = 5
    throttling_burst_limit = 10
  }
}

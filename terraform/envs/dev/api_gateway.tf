# api_gateway.tf

# ##############################
# API Gateway: Rest API
# ##############################
resource "aws_api_gateway_rest_api" "main" {
  # checkov:skip=CKV_AWS_237:Brief downtime is fine in dev if the API is replaced
  name        = local.api_gtw_name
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

# ##############################
# API Gateway Resouce
# ##############################
# resource
resource "aws_api_gateway_resource" "chat" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_rest_api.main.root_resource_id
  path_part   = "chat" # path
}

# method: post
resource "aws_api_gateway_method" "chat" {
  # checkov:skip=CKV2_AWS_53:The Lambda validates the request
  rest_api_id   = aws_api_gateway_rest_api.main.id
  resource_id   = aws_api_gateway_resource.chat.id
  http_method   = "POST"
  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.cognito.id
}

# integration: aws proxy
resource "aws_api_gateway_integration" "chat" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.chat.id
  http_method             = aws_api_gateway_method.chat.http_method
  type                    = "AWS_PROXY"
  integration_http_method = "POST"
  uri                     = aws_lambda_function.lambda_chat.invoke_arn
}

# lambda permission
resource "aws_lambda_permission" "api" {
  statement_id  = "AllowApiGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.lambda_chat.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.main.execution_arn}/*/POST/chat"
}

# response: error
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
# Deployment
# ##############################
resource "aws_api_gateway_deployment" "main" {
  rest_api_id = aws_api_gateway_rest_api.main.id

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

  depends_on = [
    aws_api_gateway_integration.chat,
    aws_api_gateway_gateway_response.error,
  ]

  lifecycle {
    create_before_destroy = true
  }
}

# ##############################
# Stage
# ##############################
resource "aws_api_gateway_stage" "main" {
  # checkov:skip=CKV_AWS_120:Chat answers must not be cached
  # checkov:skip=CKV2_AWS_4:Access logs only, execution logs would add an unmanaged log group
  # checkov:skip=CKV2_AWS_29:WAF not needed for dev, the API requires sign-in
  # checkov:skip=CKV2_AWS_51:Users authenticate with Cognito, not client certificates
  rest_api_id          = aws_api_gateway_rest_api.main.id
  deployment_id        = aws_api_gateway_deployment.main.id
  stage_name           = "api"
  xray_tracing_enabled = true

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api.arn
    format = jsonencode({
      requestId          = "$context.requestId"
      userId             = "$context.authorizer.claims.sub"
      callerIp           = "$context.identity.sourceIp"
      requestTime        = "$context.requestTime"
      httpMethod         = "$context.httpMethod"
      path               = "$context.path"
      status             = "$context.status"
      latencyMs          = "$context.responseLatency"
      integrationLatency = "$context.integration.latency"
      error              = "$context.error.message"
      integrationError   = "$context.integration.error"
    })
  }
}

resource "aws_api_gateway_method_settings" "all" {
  # checkov:skip=CKV_AWS_225:Chat answers must not be cached
  # checkov:skip=CKV_AWS_308:Chat answers must not be cached
  rest_api_id = aws_api_gateway_rest_api.main.id
  stage_name  = aws_api_gateway_stage.main.stage_name
  method_path = "*/*"

  # throttling
  settings {
    throttling_rate_limit  = 5
    throttling_burst_limit = 10
  }
}

# ##############################
# Cloudwatch
# ##############################
resource "aws_cloudwatch_log_group" "api" {
  # checkov:skip=CKV_AWS_338:60-day retention, same as the invocation logs
  name              = "/aws/apigateway/${local.name_prefix}-api"
  retention_in_days = 60
  kms_key_id        = data.aws_kms_alias.logs.target_key_arn
}

output "bucket_name_app" {
  description = "App bucket"
  value       = aws_s3_bucket.app.id
}

# ##############################
# bedrock
# ##############################
output "bedrock_knowledge_base_id" {
  description = "Runbook knowledge base"
  value       = aws_bedrockagent_knowledge_base.runbooks.id
}

output "bedrock_knowledge_base_data_source_id" {
  description = "Runbook data source, used to start an ingestion job"
  value       = aws_bedrockagent_data_source.runbooks.data_source_id
}

output "bedrock_guardrail_id" {
  description = "Guardrail used by the chat backend"
  value       = aws_bedrock_guardrail.main.guardrail_id
}

output "bedrock_guardrail_version" {
  description = "Published guardrail version"
  value       = aws_bedrock_guardrail_version.main.version
}

output "dynamodb_tb_chat" {
  description = "Chat history table"
  value       = aws_dynamodb_table.chat.name
}

output "lambda_function_name_chat" {
  description = "Lambda function name - chat"
  value       = aws_lambda_function.lambda_chat.function_name
}

output "cognito_user_pool_id" {
  description = "Cognito user pool"
  value       = aws_cognito_user_pool.main.id
}

output "web_client_id" {
  description = "Cognito client used by the UI"
  value       = aws_cognito_user_pool_client.web.id
}

# ##############################
# Web
# ##############################
output "api_url" {
  description = "Chat API address"
  value       = aws_api_gateway_stage.main.invoke_url
}

output "web_login_url" {
  description = "Base URL of the Cognito login pages"
  value       = local.web_login_url
}

output "web_url" {
  description = "Address of the assistant"
  value       = local.web_url
}

output "web_domain" {
  description = "Web domain"
  value       = local.web_domain
}

output "monitor_metrics_dashboard_url" {
  description = "Metrics dashboard for the admin"
  value       = "https://${local.region}.console.aws.amazon.com/cloudwatch/home?region=${local.region}#dashboards/dashboard/${aws_cloudwatch_dashboard.metrics.dashboard_name}"
}

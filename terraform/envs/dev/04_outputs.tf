output "app_bucket_name" {
  description = "App bucket"
  value       = aws_s3_bucket.app.id
}

output "knowledge_base_id" {
  description = "Runbook knowledge base"
  value       = aws_bedrockagent_knowledge_base.runbooks.id
}

output "knowledge_base_data_source_id" {
  description = "Runbook data source, used to start an ingestion job"
  value       = aws_bedrockagent_data_source.runbooks.data_source_id
}

output "chat_table_name" {
  description = "Chat history table"
  value       = aws_dynamodb_table.chat.name
}

output "chat_function_name" {
  description = "Chat Lambda"
  value       = aws_lambda_function.chat.function_name
}

output "user_pool_id" {
  description = "Cognito user pool"
  value       = aws_cognito_user_pool.main.id
}

output "web_client_id" {
  description = "Cognito client used by the UI"
  value       = aws_cognito_user_pool_client.web.id
}

output "login_url" {
  description = "Base URL of the Cognito login pages"
  value       = "https://${aws_cognito_user_pool_domain.main.domain}.auth.${local.region}.amazoncognito.com"
}

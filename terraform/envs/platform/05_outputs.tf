output "gh_role_platform_arn" {
  description = "GitHub variable AWS_ROLE_PLATFORM_ARN (`platform` environment)"
  value       = aws_iam_role.ci["gh-platform"].arn
}

output "gh_role_dev_arn" {
  description = "GitHub variable AWS_ROLE_DEV_ARN (`dev` environment)"
  value       = aws_iam_role.ci["gh-dev"].arn
}

output "gh_role_eval_arn" {
  description = "GitHub variable AWS_ROLE_EVAL_ARN (`eval` environment)"
  value       = aws_iam_role.eval["gh-eval"].arn
}

output "gh_role_plan_arn" {
  description = "GitHub variable AWS_ROLE_PLAN_ARN (repository)"
  value       = aws_iam_role.gh_plan.arn
}

output "bedrock_role_eval_arn" {
  description = "Service role for Bedrock model evaluation jobs"
  value       = aws_iam_role.eval["bedrock-eval"].arn
}

output "project_bucket_name" {
  description = "Project bucket"
  value       = aws_s3_bucket.project.id
}

output "log_bucket_name" {
  description = "Log bucket: model inputs and responses, audit trail"
  value       = aws_s3_bucket.logs.id
}

output "log_key_arn" {
  description = "KMS key for the project's logs"
  value       = aws_kms_key.logs.arn
}

output "cost_dashboard_url" {
  description = "Dashboards in the billing console, for the admin"
  value       = "https://console.aws.amazon.com/costmanagement/home#/dashboards"
}

output "alert_topic_arn" {
  description = "SNS topic for alarms and budget alerts"
  value       = aws_sns_topic.alerts.arn
}

output "cost_report_arn" {
  description = "Monthly cost report, used to run it by hand"
  value       = aws_cloudformation_stack.cost_dashboard.outputs["ReportArn"]
}

output "audit_trail_arn" {
  description = "CloudTrail trail: account activity and log bucket access"
  value       = aws_cloudtrail.audit.arn
}

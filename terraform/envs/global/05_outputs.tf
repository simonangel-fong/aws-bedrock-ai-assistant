output "gh_plan_role_arn" {
  description = "GitHub variable AWS_PLAN_ROLE_ARN (plan job)"
  value       = aws_iam_role.ci["gh-plan"].arn
}

output "gh_deploy_role_arn" {
  description = "GitHub variable AWS_DEPLOY_ROLE_ARN (apply-dev and destroy-dev jobs)"
  value       = aws_iam_role.ci["gh-deploy"].arn
}

output "gh_global_role_arn" {
  description = "GitHub variable AWS_GLOBAL_ROLE_ARN (apply-global job)"
  value       = aws_iam_role.ci["gh-global"].arn
}

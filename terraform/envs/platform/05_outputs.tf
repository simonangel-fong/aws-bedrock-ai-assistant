output "gh_role_platform_arn" {
  description = "GitHub variable AWS_ROLE_PLATFORM_ARN (`platform` environment)"
  value       = aws_iam_role.ci["gh-platform"].arn
}

output "gh_role_dev_arn" {
  description = "GitHub variable AWS_ROLE_DEV_ARN (`dev` environment)"
  value       = aws_iam_role.ci["gh-dev"].arn
}

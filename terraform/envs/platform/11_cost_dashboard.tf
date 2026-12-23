# cost_dashboard.tf

locals {
  cost_dashboard_name = "${local.project_name}-cost"
  cost_report_name    = "${local.project_name}-cost-report"

  cost_report_role_arn = "arn:aws:iam::${local.account_id}:role/${local.cost_report_name}"

  project_cost = {
    CostCategories = {
      Key    = aws_ce_cost_category.project.name
      Values = [local.project_name]
    }
  }

  project_model_cost = {
    Tags = {
      Key    = aws_ce_cost_allocation_tag.main["iamPrincipal/Project"].tag_key
      Values = [local.project_name]
    }
  }

  cost_widgets = [
    { title = "Cost by service and month", start = "-P3M", granularity = "MONTHLY", group = "SERVICE", filter = local.project_cost, visual = null },
    { title = "Monthly cost by service", start = "-P6M", granularity = "MONTHLY", group = "SERVICE", filter = local.project_cost, visual = "STACK" },
    { title = "Daily cost by service", start = "-P1M", granularity = "DAILY", group = "SERVICE", filter = local.project_cost, visual = "STACK" },
    { title = "Daily model cost by token type", start = "-P1M", granularity = "DAILY", group = "USAGE_TYPE", filter = local.project_model_cost, visual = "STACK" },
  ]
}

# ##############################
# IAM: monthly report role
# ##############################
data "aws_iam_policy_document" "cost_report_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["bcm-dashboards.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:bcm-dashboards::${local.account_id}:*"]
    }
  }
}

data "aws_iam_policy_document" "cost_report" {
  statement {
    sid       = "ReadDashboard"
    actions   = ["bcm-dashboards:GetDashboard"]
    resources = ["arn:aws:bcm-dashboards::${local.account_id}:dashboard/*"]
  }

  statement {
    sid = "ReadCosts"
    actions = [
      "billing:ListBillingViews",
      "ce:GetCostAndUsage",
      "ce:GetCostCategories",
      "ce:GetDimensionValues",
      "ce:GetTags",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role" "cost_report" {
  name               = local.cost_report_name
  description        = "Reads the cost dashboard for the monthly report."
  assume_role_policy = data.aws_iam_policy_document.cost_report_trust.json
}

resource "aws_iam_role_policy" "cost_report" {
  name   = "cost-report"
  role   = aws_iam_role.cost_report.id
  policy = data.aws_iam_policy_document.cost_report.json
}

# ##############################
# Cost dashboard and monthly report
# ##############################
resource "aws_cloudformation_stack" "cost_dashboard" {
  # checkov:skip=CKV_AWS_124:Applied by an admin, who sees the result
  name   = local.cost_dashboard_name
  region = "us-east-1"

  template_body = jsonencode({
    AWSTemplateFormatVersion = "2010-09-09"
    Description              = "Cost dashboard of ${local.project_name}."

    Resources = {
      Dashboard = {
        Type = "AWS::BCM::Dashboard"
        Properties = {
          Name        = local.cost_dashboard_name
          Description = "DevOps assistant: cost by service and model."
          Widgets = [
            for widget in local.cost_widgets : {
              Title  = widget.title
              Width  = 3
              Height = 6
              Configs = [{
                QueryParameters = {
                  CostAndUsage = {
                    Metrics     = ["UnblendedCost"]
                    Granularity = widget.granularity
                    GroupBy     = [{ Key = widget.group, Type = "DIMENSION" }]
                    Filter      = widget.filter
                    TimeRange = {
                      StartTime = { Type = "RELATIVE", Value = widget.start }
                      EndTime   = { Type = "RELATIVE", Value = "P0M" }
                    }
                  }
                }
                DisplayConfig = {
                  for key, value in {
                    Table = widget.visual == null ? {} : null
                    Graph = widget.visual == null ? null : { UnblendedCost = { VisualType = widget.visual } }
                  } : key => value if value != null
                }
              }]
            }
          ]
        }
      }

      MonthlyReport = {
        Type = "AWS::BCM::ScheduledReport"
        Properties = {
          Name                            = local.cost_report_name
          Description                     = "DevOps assistant: monthly cost report."
          DashboardArn                    = { "Fn::GetAtt" = ["Dashboard", "Arn"] }
          ScheduledReportExecutionRoleArn = local.cost_report_role_arn
          ScheduleConfig = {
            ScheduleExpression         = "cron(0 9 5 * ? *)"
            ScheduleExpressionTimeZone = "America/Toronto"
            SchedulePeriod             = { EndTime = "2029-12-01T00:00:00Z" }
            State                      = "ENABLED"
          }
        }
      }
    }

    Outputs = {
      DashboardArn = { Value = { "Fn::GetAtt" = ["Dashboard", "Arn"] } }
      ReportArn    = { Value = { "Fn::GetAtt" = ["MonthlyReport", "Arn"] } }
    }
  })

  depends_on = [aws_iam_role_policy.cost_report]
}

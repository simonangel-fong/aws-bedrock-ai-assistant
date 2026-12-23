# alerts.tf

locals {
  alert_topic_name     = "${local.project_name}-alerts"
  project_budget_name  = "${local.project_name}-monthly"
  project_budget_limit = 10 # USD

  budget_alerts = {
    warning  = { type = "ACTUAL", percent = 80 }
    exceeded = { type = "ACTUAL", percent = 100 }
    forecast = { type = "FORECASTED", percent = 100 }
  }
}

# ##############################
# SNS topic
# ##############################
resource "aws_sns_topic" "alerts" {
  name              = local.alert_topic_name
  kms_master_key_id = aws_kms_key.logs.arn
}

data "aws_iam_policy_document" "alert_topic" {
  statement {
    sid       = "AlarmsAndBudgetsPublish"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alerts.arn]

    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com", "budgets.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_sns_topic_policy" "alerts" {
  arn    = aws_sns_topic.alerts.arn
  policy = data.aws_iam_policy_document.alert_topic.json
}

# ##############################
# Project budget
# ##############################
resource "aws_budgets_budget" "project" {
  name         = local.project_budget_name
  budget_type  = "COST"
  time_unit    = "MONTHLY"
  limit_amount = local.project_budget_limit
  limit_unit   = "USD"

  cost_filter {
    name   = "CostCategory"
    values = [join("$", [aws_ce_cost_category.project.name, local.project_name])]
  }

  dynamic "notification" {
    for_each = local.budget_alerts

    content {
      notification_type         = notification.value.type
      comparison_operator       = "GREATER_THAN"
      threshold                 = notification.value.percent
      threshold_type            = "PERCENTAGE"
      subscriber_sns_topic_arns = [aws_sns_topic.alerts.arn]
    }
  }

  depends_on = [aws_sns_topic_policy.alerts]
}

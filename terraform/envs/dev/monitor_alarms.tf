# alarms.tf

locals {
  alert_topic_arn = "arn:aws:sns:${local.region}:${local.account_id}:${local.project_name}-alerts"

  dimensions_api   = { ApiName = aws_api_gateway_rest_api.main.name, Stage = aws_api_gateway_stage.main.stage_name }
  dimensions_chat  = { FunctionName = aws_lambda_function.lambda_chat.function_name }
  dimensions_model = { ModelId = local.bedrock_model_id_chat }

  daily_model_cost_limit = 1 # USD
}

# ##############################
# App
# ##############################
# server error 5XX
resource "aws_cloudwatch_metric_alarm" "server_errors" {
  alarm_name          = "${local.name_prefix}-server-errors"
  alarm_description   = "2 or more failed requests (5XX) in 15 minutes."
  namespace           = "AWS/ApiGateway"
  metric_name         = "5XXError"
  dimensions          = local.dimensions_api
  statistic           = "Sum"
  period              = 900
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 2
  treat_missing_data  = "notBreaching"
  alarm_actions       = [local.alert_topic_arn]
}

# p95 latency
resource "aws_cloudwatch_metric_alarm" "slow_answers" {
  alarm_name          = "${local.name_prefix}-slow-answers"
  alarm_description   = "p95 latency above 15 seconds for 15 minutes. API Gateway gives up at 29 seconds."
  namespace           = "AWS/ApiGateway"
  metric_name         = "Latency"
  dimensions          = local.dimensions_api
  extended_statistic  = "p95"
  period              = 900
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = 15000
  treat_missing_data  = "notBreaching"
  alarm_actions       = [local.alert_topic_arn]
}

# History errors
resource "aws_cloudwatch_metric_alarm" "history_not_saved" {
  alarm_name          = "${local.name_prefix}-history-not-saved"
  alarm_description   = "A chat was answered but not saved."
  namespace           = "DevOpsAssistant"
  metric_name         = "HistorySaveErrors"
  dimensions          = local.dimensions_chat
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = [local.alert_topic_arn]
}

# ##############################
# Cost
# ##############################
resource "aws_cloudwatch_metric_alarm" "model_cost" {
  alarm_name          = "${local.name_prefix}-model-cost"
  alarm_description   = "Estimated chat model cost above USD ${local.daily_model_cost_limit} in a day."
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = local.daily_model_cost_limit
  treat_missing_data  = "notBreaching"
  alarm_actions       = [local.alert_topic_arn]

  metric_query {
    id          = "cost"
    expression  = "(input * ${local.chat_model_price.input} + output * ${local.chat_model_price.output}) / 1000000"
    label       = "Estimated model cost (USD)"
    return_data = true
  }

  dynamic "metric_query" {
    for_each = { input = "InputTokenCount", output = "OutputTokenCount" }

    content {
      id = metric_query.key

      metric {
        namespace   = "AWS/Bedrock"
        metric_name = metric_query.value
        dimensions  = local.dimensions_model
        stat        = "Sum"
        period      = 86400
      }
    }
  }
}

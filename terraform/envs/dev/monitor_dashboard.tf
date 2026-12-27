# dashboard.tf

locals {
  dashboard_name = "${local.name_prefix}-metrics"

  # USD per 1M tokens
  chat_model_price = { input = 0.11, output = 0.55 }

  dim_api       = ["ApiName", aws_api_gateway_rest_api.main.name, "Stage", aws_api_gateway_stage.main.stage_name]
  dim_lambda    = ["FunctionName", aws_lambda_function.lambda_chat.function_name]
  dim_model     = ["ModelId", local.bedrock_model_id_chat]
  dim_guardrail = ["GuardrailArn", aws_bedrock_guardrail.main.guardrail_arn, "GuardrailVersion", aws_bedrock_guardrail_version.main.version]

  # ##############################
  # Metrics
  # ##############################
  api_metric       = { for name in ["Count", "4XXError", "5XXError", "Latency"] : name => concat(["AWS/ApiGateway", name], local.dim_api) }
  lambda_metric    = { for name in ["Errors", "Throttles", "Duration", "ConcurrentExecutions"] : name => concat(["AWS/Lambda", name], local.dim_lambda) }
  guardrail_metric = { for name in ["Invocations", "InvocationsIntervened", "InvocationLatency", "TextUnitCount"] : name => concat(["AWS/Bedrock/Guardrails", name], local.dim_guardrail) }

  model_metric = {
    for name in ["Invocations", "InvocationClientErrors", "InvocationServerErrors", "InvocationThrottles", "InvocationLatency", "InputTokenCount", "OutputTokenCount"] :
    name => concat(["AWS/Bedrock", name], local.dim_model)
  }

  answer_metric = {
    for name in ["CitedAnswers", "UncitedAnswers", "NoRunbookFound", "InputBlocked", "OutputBlocked", "OutputMasked", "TruncatedAnswers", "HistorySaveErrors"] :
    name => concat(["DevOpsAssistant", name], local.dim_lambda)
  }

  # ##############################
  # Widgets
  # ##############################
  tile  = { view = "singleValue", setPeriodToTimeRange = true, stat = "Sum" }
  graph = { view = "timeSeries", period = 3600, stat = "Sum", yAxis = { left = { min = 0 } } }

  dashboard_rows = [
    {
      height = 4
      widgets = [
        merge(local.tile, { title = "Requests", metrics = [concat(local.api_metric["Count"], [{ label = "requests" }])] }),
        merge(local.tile, { title = "Server errors (5XX)", metrics = [concat(local.api_metric["5XXError"], [{ label = "errors" }])] }),
        merge(local.tile, { title = "Latency p95", stat = "p95", metrics = [concat(local.api_metric["Latency"], [{ label = "p95" }])] }),
        merge(local.tile, { title = "Answers with a citation", metrics = [
          [{ expression = "100 * cited / (cited + uncited)", label = "%", id = "rate" }],
          concat(local.answer_metric["CitedAnswers"], [{ id = "cited", visible = false }]),
          concat(local.answer_metric["UncitedAnswers"], [{ id = "uncited", visible = false }]),
        ] }),
        merge(local.tile, { title = "Blocked by guardrail", metrics = [
          [{ expression = "input + output", label = "blocked", id = "blocked" }],
          concat(local.answer_metric["InputBlocked"], [{ id = "input", visible = false }]),
          concat(local.answer_metric["OutputBlocked"], [{ id = "output", visible = false }]),
        ] }),
        merge(local.tile, { title = "Estimated model cost", singleValueFullPrecision = true, metrics = [
          [{ expression = "(input * ${local.chat_model_price.input} + output * ${local.chat_model_price.output}) / 1000000", label = "USD", id = "cost" }],
          concat(local.model_metric["InputTokenCount"], [{ id = "input", visible = false }]),
          concat(local.model_metric["OutputTokenCount"], [{ id = "output", visible = false }]),
        ] }),
      ]
    },
    {
      height = 6
      widgets = [
        merge(local.graph, { title = "API: requests and errors", metrics = [for name in ["Count", "4XXError", "5XXError"] : local.api_metric[name]] }),
        merge(local.graph, {
          title       = "API: latency (ms)"
          metrics     = [for stat in ["p50", "p95"] : concat(local.api_metric["Latency"], [{ stat = stat, label = stat }])]
          annotations = { horizontal = [{ label = "API Gateway limit", value = 29000 }] }
        }),
      ]
    },
    {
      height = 6
      widgets = [
        merge(local.graph, { title = "Lambda: errors and throttles", metrics = [for name in ["Errors", "Throttles"] : local.lambda_metric[name]] }),
        merge(local.graph, { title = "Lambda: duration p95 (ms)", stat = "p95", metrics = [local.lambda_metric["Duration"]] }),
        merge(local.graph, { title = "Lambda: concurrency", stat = "Maximum", metrics = [local.lambda_metric["ConcurrentExecutions"]] }),
      ]
    },
    {
      height = 6
      widgets = [
        merge(local.graph, { title = "Model: calls and errors", metrics = [for name in ["Invocations", "InvocationClientErrors", "InvocationServerErrors", "InvocationThrottles"] : local.model_metric[name]] }),
        merge(local.graph, { title = "Model: latency p95 (ms)", stat = "p95", metrics = [local.model_metric["InvocationLatency"]] }),
        merge(local.graph, { title = "Model: tokens", metrics = [for name in ["InputTokenCount", "OutputTokenCount"] : local.model_metric[name]] }),
      ]
    },
    {
      height = 6
      widgets = [
        merge(local.graph, { title = "Guardrail: calls and interventions", metrics = [for name in ["Invocations", "InvocationsIntervened"] : local.guardrail_metric[name]] }),
        merge(local.graph, { title = "Guardrail: latency p95 (ms)", stat = "p95", metrics = [local.guardrail_metric["InvocationLatency"]] }),
        merge(local.graph, { title = "Guardrail: text units", metrics = [local.guardrail_metric["TextUnitCount"]] }),
      ]
    },
    {
      height = 6
      widgets = [
        merge(local.graph, { title = "Answers: citations", metrics = [for name in ["CitedAnswers", "UncitedAnswers", "NoRunbookFound"] : local.answer_metric[name]] }),
        merge(local.graph, { title = "Answers: problems", metrics = [for name in ["InputBlocked", "OutputBlocked", "OutputMasked", "TruncatedAnswers", "HistorySaveErrors"] : local.answer_metric[name]] }),
        {
          title = "Requests per user"
          view  = "table"
          query = "SOURCE '${aws_cloudwatch_log_group.api.name}' | filter ispresent(userId) and userId != '-' | stats count(*) as requests by userId | sort requests desc"
        },
      ]
    },
  ]
}

# ##############################
# Dashboard
# ##############################
resource "aws_cloudwatch_dashboard" "metrics" {
  dashboard_name = local.dashboard_name

  dashboard_body = jsonencode({
    start = "-P7D"
    widgets = flatten([
      for r, row in local.dashboard_rows : [
        for w, widget in row.widgets : {
          type       = can(widget.query) ? "log" : "metric"
          x          = w * 24 / length(row.widgets)
          y          = sum(concat([0], [for above in slice(local.dashboard_rows, 0, r) : above.height]))
          width      = 24 / length(row.widgets)
          height     = row.height
          properties = merge({ region = local.region }, widget)
        }
      ]
    ])
  })
}

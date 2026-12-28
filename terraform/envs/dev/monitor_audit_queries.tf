# audit_queries.tf

locals {
  audit_log_groups = {
    api  = aws_cloudwatch_log_group.api.name
    chat = aws_cloudwatch_log_group.lambda_chat.name
  }

  audit_queries = {
    activity-by-user = {
      logs  = ["api"]
      query = <<-EOT
        filter userId != '-'
        | stats count(*) as requests, fromMillis(min(@timestamp)) as first_request, fromMillis(max(@timestamp)) as last_request by userId, callerIp, status
        | sort requests desc
      EOT
    }

    one-request = {
      logs  = ["api", "chat"]
      query = <<-EOT
        fields @timestamp, coalesce(userId, user_id) as user, coalesce(callerIp, source_ip) as ip, status, session_id, guardrail, runbooks_found, @message
        | filter coalesce(requestId, request_id) = 'REPLACE_WITH_REQUEST_ID'
        | sort @timestamp asc
      EOT
    }

    blocked-refused = {
      logs  = ["api", "chat"]
      query = <<-EOT
        fields @timestamp, coalesce(requestId, request_id) as request, coalesce(userId, user_id) as user, coalesce(callerIp, source_ip) as ip, coalesce(guardrail, 'refused') as reason, status
        | filter guardrail in ['input_blocked', 'output_blocked'] or (ispresent(httpMethod) and status in ['401', '403'])
        | sort @timestamp desc
      EOT
    }
  }
}

resource "aws_cloudwatch_query_definition" "audit" {
  for_each = local.audit_queries

  name            = "${local.project_name}-audit/${each.key}"
  log_group_names = [for log in each.value.logs : local.audit_log_groups[log]]
  query_string    = each.value.query
}

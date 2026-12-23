# audit_queries.tf

data "aws_regions" "enabled" {}

locals {
  audit_database_name  = "${replace(local.project_name, "-", "_")}_audit"
  audit_workgroup_name = "${local.project_name}-audit"
  audit_workgroup_arn  = "arn:aws:athena:${local.region}:${local.account_id}:workgroup/${local.audit_workgroup_name}"
  audit_query_limit_gb = 10

  audit_glue_arns = [
    "arn:aws:glue:${local.region}:${local.account_id}:database/${local.audit_database_name}",
    "arn:aws:glue:${local.region}:${local.account_id}:table/${local.audit_database_name}/*",
  ]

  audit_day_projection = {
    "projection.enabled"           = "true"
    "projection.day.type"          = "date"
    "projection.day.format"        = "yyyy/MM/dd"
    "projection.day.range"         = "2026/12/01,NOW"
    "projection.day.interval"      = "1"
    "projection.day.interval.unit" = "DAYS"
  }

  message_type = "struct<role:string,content:array<struct<text:string>>>"

  audit_tables = {
    chats = {
      description  = "Model calls: question, answer, user"
      location     = "s3://${local.log_bucket_name}/${local.bedrock_log_prefix}/AWSLogs/${local.account_id}/BedrockModelInvocationLogs/${local.region}"
      path         = "$${day}"
      projection   = {}
      input_format = "org.apache.hadoop.mapred.TextInputFormat"
      serde        = "org.openx.data.jsonserde.JsonSerDe"
      partitions   = ["day"]
      columns = {
        timestamp       = "string"
        operation       = "string"
        modelid         = "string"
        identity        = "struct<arn:string>"
        requestmetadata = "struct<user_id:string,session_id:string,request_id:string>"
        input           = "struct<inputbodyjson:struct<messages:array<${local.message_type}>>>"
        output          = "struct<outputbodyjson:struct<output:struct<message:${local.message_type}>,stopreason:string>>"
      }
    }

    activity = {
      description = "Audit trail: AWS activity, log bucket and chat table access"
      location    = "s3://${local.log_bucket_name}/${local.audit_log_prefix}/AWSLogs/${local.account_id}/CloudTrail"
      path        = "$${region}/$${day}"
      projection = {
        "projection.region.type"   = "enum"
        "projection.region.values" = join(",", sort(data.aws_regions.enabled.names))
      }
      input_format = "com.amazon.emr.cloudtrail.CloudTrailInputFormat"
      serde        = "org.apache.hive.hcatalog.data.JsonSerDe"
      partitions   = ["region", "day"]
      columns = {
        eventtime         = "string"
        eventsource       = "string"
        eventname         = "string"
        eventcategory     = "string"
        eventtype         = "string"
        eventid           = "string"
        requestid         = "string"
        readonly          = "string"
        useridentity      = "struct<type:string,arn:string,username:string,invokedby:string,sessioncontext:struct<attributes:struct<mfaauthenticated:string>,sessionissuer:struct<arn:string>>>"
        sourceipaddress   = "string"
        useragent         = "string"
        errorcode         = "string"
        errormessage      = "string"
        requestparameters = "string"
        responseelements  = "string"
      }
    }
  }

  audit_queries = {
    conversation = {
      description = "Question and answer. Parameters: first day, last day, then a request, session or user ID. Values in single quotes, days as '2026/12/22'."
      query       = <<-SQL
        WITH calls AS (
          SELECT
            "timestamp" AS time,
            requestmetadata.user_id AS user_id,
            requestmetadata.session_id AS session_id,
            requestmetadata.request_id AS request_id,
            modelid AS model,
            array_join(transform(element_at(input.inputbodyjson.messages, -1).content, part -> part.text), '') AS prompt,
            array_join(transform(output.outputbodyjson.output.message.content, part -> part.text), '') AS answer
          FROM chats
          WHERE operation = 'Converse'
            AND day BETWEEN ? AND ?
        )
        SELECT
          time, user_id, session_id, request_id, model,
          regexp_replace(prompt, '^<runbook id=[\s\S]*</runbook>\s*', '') AS question,
          answer,
          prompt AS question_with_runbooks
        FROM calls
        WHERE ? IN (request_id, session_id, user_id)
        ORDER BY time
      SQL
    }

    aws-changes = {
      description = "AWS changes, sign-ins and roles assumed by people and roles. Parameters: first day, last day. Values in single quotes, as '2026/12/22'."
      query       = <<-SQL
        SELECT
          eventtime AS time,
          coalesce(useridentity.arn, useridentity.username, useridentity.type) AS who,
          sourceipaddress AS source_ip,
          region,
          eventsource AS service,
          eventname AS action,
          coalesce(errorcode, errormessage, 'success') AS result,
          strpos(
            concat(coalesce(useridentity.arn, ''), coalesce(requestparameters, ''), coalesce(responseelements, '')),
            '${local.project_name}'
          ) > 0 AS names_this_project,
          requestparameters AS details
        FROM activity
        WHERE eventcategory = 'Management'
          AND (readonly = 'false' OR eventname LIKE 'AssumeRole%')
          AND coalesce(useridentity.type, 'AWSService') <> 'AWSService'
          AND day BETWEEN ? AND ?
        ORDER BY eventtime DESC
      SQL
    }

    chat-data-access = {
      description = "Who read, overwrote or deleted chat logs and the chat table, without the app's own use. Parameters: first day, last day. Values in single quotes, as '2026/12/22'."
      query       = <<-SQL
        SELECT
          eventtime AS time,
          coalesce(useridentity.arn, useridentity.username, useridentity.type) AS who,
          sourceipaddress AS source_ip,
          eventsource AS service,
          eventname AS action,
          coalesce(errorcode, 'success') AS result,
          coalesce(json_extract_scalar(requestparameters, '$.key'), json_extract_scalar(requestparameters, '$.tableName')) AS target
        FROM activity
        WHERE eventcategory = 'Data'
          AND region = '${local.region}'
          AND coalesce(useridentity.type, '') <> 'AWSService'
          AND (
            (eventsource = 's3.amazonaws.com' AND (
              readonly = 'false'
              OR json_extract_scalar(requestparameters, '$.key') LIKE '${local.bedrock_log_prefix}/%'
            ))
            OR (eventsource = 'dynamodb.amazonaws.com' AND NOT (
              eventname IN ('Query', 'PutItem')
              AND coalesce(useridentity.sessioncontext.sessionissuer.arn, '') = 'arn:aws:iam::${local.account_id}:role/${local.dev_prefix}-chat'
            ))
          )
          AND day BETWEEN ? AND ?
        ORDER BY eventtime DESC
      SQL
    }
  }
}

# ##############################
# Tables
# ##############################
resource "aws_glue_catalog_database" "audit" {
  name        = local.audit_database_name
  description = "Audit tables on the log bucket."
}

resource "aws_glue_catalog_table" "audit" {
  for_each = local.audit_tables

  name          = each.key
  description   = each.value.description
  database_name = aws_glue_catalog_database.audit.name
  table_type    = "EXTERNAL_TABLE"

  parameters = merge(local.audit_day_projection, each.value.projection, {
    EXTERNAL                    = "TRUE"
    "storage.location.template" = "${each.value.location}/${each.value.path}"
  })

  dynamic "partition_keys" {
    for_each = each.value.partitions

    content {
      name = partition_keys.value
      type = "string"
    }
  }

  storage_descriptor {
    location      = each.value.location
    input_format  = each.value.input_format
    output_format = "org.apache.hadoop.hive.ql.io.HiveIgnoreKeyTextOutputFormat"

    ser_de_info {
      serialization_library = each.value.serde
    }

    dynamic "columns" {
      for_each = each.value.columns

      content {
        name = columns.key
        type = columns.value
      }
    }
  }
}

# ##############################
# Athena
# ##############################
resource "aws_athena_workgroup" "audit" {
  # checkov:skip=CKV_AWS_159:Managed results are encrypted with the log key, checkov only reads result_configuration
  name        = local.audit_workgroup_name
  description = "Audit queries. Results are kept 24 hours."

  configuration {
    enforce_workgroup_configuration = true
    bytes_scanned_cutoff_per_query  = local.audit_query_limit_gb * pow(1024, 3)

    managed_query_results_configuration {
      enabled = true

      encryption_configuration {
        kms_key = aws_kms_key.logs.arn
      }
    }
  }
}

resource "aws_athena_named_query" "audit" {
  for_each = local.audit_queries

  name        = "audit-${each.key}"
  description = each.value.description
  workgroup   = aws_athena_workgroup.audit.id
  database    = aws_glue_catalog_database.audit.name
  query       = each.value.query
}

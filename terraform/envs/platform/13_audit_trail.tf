# audit_trail.tf

locals {
  audit_trail_name     = "${local.project_name}-audit"
  audit_trail_arn      = "arn:aws:cloudtrail:${local.region}:${local.account_id}:trail/${local.audit_trail_name}"
  audit_log_prefix     = "cloudtrail"
  audit_retention_days = 365

  chat_table_arn = "arn:aws:dynamodb:${local.region}:${local.account_id}:table/${local.dev_prefix}-chat"
}

# ##############################
# CloudTrail
# ##############################
resource "aws_cloudtrail" "audit" {
  # checkov:skip=CKV_AWS_252:No consumer for a notification on each log file
  # checkov:skip=CKV2_AWS_10:Queried in S3 with Athena, a CloudWatch copy adds cost
  name                       = local.audit_trail_name
  s3_bucket_name             = aws_s3_bucket.logs.id
  s3_key_prefix              = local.audit_log_prefix
  kms_key_id                 = aws_kms_key.logs.arn
  is_multi_region_trail      = true
  enable_log_file_validation = true

  advanced_event_selector {
    name = "Account activity"

    field_selector {
      field  = "eventCategory"
      equals = ["Management"]
    }
  }

  advanced_event_selector {
    name = "Log bucket objects, except uploads"

    field_selector {
      field  = "eventCategory"
      equals = ["Data"]
    }

    field_selector {
      field  = "resources.type"
      equals = ["AWS::S3::Object"]
    }

    field_selector {
      field       = "resources.ARN"
      starts_with = ["${local.log_bucket_arn}/"]
    }

    field_selector {
      field      = "eventName"
      not_equals = ["PutObject"]
    }
  }

  advanced_event_selector {
    name = "Chat log uploads"

    field_selector {
      field  = "eventCategory"
      equals = ["Data"]
    }

    field_selector {
      field  = "resources.type"
      equals = ["AWS::S3::Object"]
    }

    field_selector {
      field       = "resources.ARN"
      starts_with = ["${local.log_bucket_arn}/${local.bedrock_log_prefix}/"]
    }

    field_selector {
      field  = "eventName"
      equals = ["PutObject"]
    }
  }

  advanced_event_selector {
    name = "Chat table"

    field_selector {
      field  = "eventCategory"
      equals = ["Data"]
    }

    field_selector {
      field  = "resources.type"
      equals = ["AWS::DynamoDB::Table"]
    }

    field_selector {
      field       = "resources.ARN"
      starts_with = ["${local.chat_table_arn}"]
    }
  }

  depends_on = [
    aws_s3_bucket_policy.logs,
    aws_s3_bucket_server_side_encryption_configuration.logs,
  ]
}

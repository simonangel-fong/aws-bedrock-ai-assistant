# dynamodb.tf
#
# Chat history. One item per question and answer, deleted after 90 days.

resource "aws_dynamodb_table" "chat" {
  # checkov:skip=CKV_AWS_28:Point-in-time recovery not needed, dev holds test chats only
  # checkov:skip=CKV_AWS_119:AWS-owned key until the project KMS key exists
  name         = "${local.name_prefix}-chat"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "user_session" # <user ID>#<session ID>
  range_key    = "created_at"

  attribute {
    name = "user_session"
    type = "S"
  }

  attribute {
    name = "created_at"
    type = "S"
  }

  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }
}

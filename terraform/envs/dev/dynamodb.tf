# dynamodb.tf

# ##############################
# DynamoDB
# ##############################
resource "aws_dynamodb_table" "chat" {
  # checkov:skip=CKV_AWS_28:Point-in-time recovery not needed, dev holds test chats only
  # checkov:skip=CKV_AWS_119:AWS-owned key is enough, dev holds test chats only
  name         = "${local.name_prefix}-chat"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "user_session"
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

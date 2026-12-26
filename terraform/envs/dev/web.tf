# web.tf

# ##############################
# Web Files
# ##############################
resource "aws_s3_object" "web" {
  # checkov:skip=CKV_AWS_186:SSE-S3 is enough, public UI files
  for_each = fileset(local.web_dir, "*.{css,html,js,svg}")

  bucket        = aws_s3_bucket.app.id
  key           = "web/${each.value}"
  source        = "${local.web_dir}/${each.value}"
  source_hash   = filemd5("${local.web_dir}/${each.value}")
  content_type  = local.web_content_types[element(split(".", each.value), -1)]
  cache_control = "no-cache"

  depends_on = [
    aws_s3_bucket_versioning.app,
    aws_s3_bucket_server_side_encryption_configuration.app,
  ]
}

resource "aws_s3_object" "web_config" {
  # checkov:skip=CKV_AWS_186:SSE-S3 is enough, public UI files
  bucket        = aws_s3_bucket.app.id
  key           = "web/config.js"
  content_type  = local.web_content_types["js"]
  cache_control = "no-cache"
  content = "export const config = ${jsonencode({
    loginUrl = local.web_login_url
    clientId = aws_cognito_user_pool_client.web.id
  })};\n"
}

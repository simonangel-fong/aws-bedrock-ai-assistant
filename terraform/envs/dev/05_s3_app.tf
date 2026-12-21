# s3_app.tf
#
#   runbooks/   knowledge base source, uploaded from sample-data/runbooks
#   web/        UI, served by CloudFront

data "aws_caller_identity" "current" {}

locals {
  account_id   = data.aws_caller_identity.current.account_id
  name_prefix  = "${local.project_name}-${local.env}"
  runbooks_dir = "${path.root}/../../../sample-data/runbooks"
}

resource "aws_s3_bucket" "app" {
  # checkov:skip=CKV_AWS_18:Access logs not needed while the bucket holds synthetic data only
  # checkov:skip=CKV_AWS_144:Replication not needed, content can be reproduced
  # checkov:skip=CKV_AWS_145:SSE-S3 until the project KMS key exists
  # checkov:skip=CKV2_AWS_62:No event consumers
  bucket        = "${local.name_prefix}-${local.account_id}"
  force_destroy = true # content comes from git
}

resource "aws_s3_bucket_public_access_block" "app" {
  bucket = aws_s3_bucket.app.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "app" {
  bucket = aws_s3_bucket.app.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "app" {
  bucket = aws_s3_bucket.app.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "app" {
  bucket = aws_s3_bucket.app.id

  rule {
    id     = "cleanup"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.app]
}

data "aws_iam_policy_document" "app_bucket" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.app.arn, "${aws_s3_bucket.app.arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  statement {
    sid       = "AllowCloudFrontWeb"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.app.arn}/web/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [aws_cloudfront_distribution.web.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "app" {
  bucket = aws_s3_bucket.app.id
  policy = data.aws_iam_policy_document.app_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.app]
}

resource "aws_s3_object" "runbooks" {
  # checkov:skip=CKV_AWS_186:SSE-S3 until the project KMS key exists
  for_each = fileset(local.runbooks_dir, "*.md")

  bucket       = aws_s3_bucket.app.id
  key          = "runbooks/${each.value}"
  source       = "${local.runbooks_dir}/${each.value}"
  source_hash  = filemd5("${local.runbooks_dir}/${each.value}")
  content_type = "text/markdown"

  depends_on = [
    aws_s3_bucket_versioning.app,
    aws_s3_bucket_server_side_encryption_configuration.app,
  ]
}

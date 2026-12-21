# s3_project.tf
#
#   evaluation/input/    model responses to judge
#   evaluation/output/   judge results and reports

locals {
  project_bucket_name = "${local.project_name}-${local.account_id}"
  project_bucket_arn  = "arn:aws:s3:::${local.project_bucket_name}"
}

resource "aws_s3_bucket" "project" {
  # checkov:skip=CKV_AWS_18:Access logs not needed while the bucket holds synthetic data only
  # checkov:skip=CKV_AWS_144:Replication not needed, content can be reproduced
  # checkov:skip=CKV_AWS_145:SSE-S3 until the project KMS key exists
  # checkov:skip=CKV2_AWS_62:No event consumers
  bucket = local.project_bucket_name
}

resource "aws_s3_bucket_public_access_block" "project" {
  bucket = aws_s3_bucket.project.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "project" {
  bucket = aws_s3_bucket.project.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "project" {
  bucket = aws_s3_bucket.project.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "project" {
  bucket = aws_s3_bucket.project.id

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

  depends_on = [aws_s3_bucket_versioning.project]
}

data "aws_iam_policy_document" "project_bucket" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [local.project_bucket_arn, "${local.project_bucket_arn}/*"]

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
}

resource "aws_s3_bucket_policy" "project" {
  bucket = aws_s3_bucket.project.id
  policy = data.aws_iam_policy_document.project_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.project]
}

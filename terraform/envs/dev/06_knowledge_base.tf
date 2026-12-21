# knowledge_base.tf
#
# Runbook knowledge base: S3 runbooks/ -> Titan Text Embeddings V2 -> S3 Vectors.
# Customer-managed type: managed knowledge bases aren't available in Canada.
#
# Terraform doesn't index the runbooks. Start an ingestion job after they change (docs/phase-3.md).

locals {
  embedding_model_arn  = "arn:aws:bedrock:${local.region}::foundation-model/amazon.titan-embed-text-v2:0"
  embedding_dimensions = 1024
}

# ##############################
# Vector store
# ##############################
resource "aws_s3vectors_vector_bucket" "runbooks" {
  # S3 Vectors reserves names that start with "aws-".
  vector_bucket_name = "${trimprefix(local.name_prefix, "aws-")}-vectors"
  force_destroy      = true # rebuilt by ingestion
}

resource "aws_s3vectors_index" "runbooks" {
  vector_bucket_name = aws_s3vectors_vector_bucket.runbooks.vector_bucket_name
  index_name         = "runbooks"
  data_type          = "float32"
  dimension          = local.embedding_dimensions
  distance_metric    = "cosine"

  # Filterable metadata is limited to 2 KB per vector, too small for the runbook text.
  metadata_configuration {
    non_filterable_metadata_keys = ["AMAZON_BEDROCK_TEXT", "AMAZON_BEDROCK_METADATA"]
  }
}

# ##############################
# IAM: knowledge base service role
# ##############################
data "aws_iam_policy_document" "kb_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["bedrock.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:bedrock:${local.region}:${local.account_id}:knowledge-base/*"]
    }
  }
}

data "aws_iam_policy_document" "kb" {
  statement {
    sid       = "EmbedText"
    actions   = ["bedrock:InvokeModel"]
    resources = [local.embedding_model_arn]
  }

  statement {
    sid       = "ListRunbooks"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.app.arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["runbooks/*"]
    }
  }

  statement {
    sid       = "ReadRunbooks"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.app.arn}/runbooks/*"]
  }

  statement {
    sid = "ReadWriteVectors"
    actions = [
      "s3vectors:GetIndex",
      "s3vectors:QueryVectors",
      "s3vectors:GetVectors",
      "s3vectors:PutVectors",
      "s3vectors:DeleteVectors",
    ]
    resources = [aws_s3vectors_index.runbooks.index_arn]
  }
}

resource "aws_iam_role" "kb" {
  name                 = "${local.name_prefix}-kb"
  description          = "Service role for the runbook knowledge base."
  assume_role_policy   = data.aws_iam_policy_document.kb_trust.json
  permissions_boundary = local.permissions_boundary
}

resource "aws_iam_role_policy" "kb" {
  name   = "knowledge-base"
  role   = aws_iam_role.kb.id
  policy = data.aws_iam_policy_document.kb.json
}

# ##############################
# Knowledge base
# ##############################
resource "aws_bedrockagent_knowledge_base" "runbooks" {
  name        = "${local.name_prefix}-runbooks"
  description = "Internal runbooks for the DevOps assistant."
  role_arn    = aws_iam_role.kb.arn

  knowledge_base_configuration {
    type = "VECTOR"

    vector_knowledge_base_configuration {
      embedding_model_arn = local.embedding_model_arn

      embedding_model_configuration {
        bedrock_embedding_model_configuration {
          dimensions          = local.embedding_dimensions
          embedding_data_type = "FLOAT32"
        }
      }
    }
  }

  storage_configuration {
    type = "S3_VECTORS"

    s3_vectors_configuration {
      index_arn = aws_s3vectors_index.runbooks.index_arn
    }
  }

  depends_on = [aws_iam_role_policy.kb]
}

resource "aws_bedrockagent_data_source" "runbooks" {
  name                 = "runbooks"
  knowledge_base_id    = aws_bedrockagent_knowledge_base.runbooks.id
  data_deletion_policy = "DELETE"

  data_source_configuration {
    type = "S3"

    s3_configuration {
      bucket_arn         = aws_s3_bucket.app.arn
      inclusion_prefixes = ["runbooks/"]
    }
  }

  # One chunk per runbook: they are short, and the steps stay together.
  vector_ingestion_configuration {
    chunking_configuration {
      chunking_strategy = "NONE"
    }
  }
}

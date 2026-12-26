# knowledge_base.tf

locals {
  # embed model
  embedding_model_arn = "arn:aws:bedrock:${local.region}::foundation-model/amazon.titan-embed-text-v2:0"
  # embed dimension
  embedding_dimensions = 1024
  # # rerank model
  # reranker_model_arn   = "arn:aws:bedrock:${local.region}::foundation-model/amazon.rerank-v1:0"
}

# ##############################
# Vector store
# ##############################
# vector bucket
resource "aws_s3vectors_vector_bucket" "runbooks" {
  vector_bucket_name = "${trimprefix(local.name_prefix, "aws-")}-vectors"
  force_destroy      = true
}

# vector index
resource "aws_s3vectors_index" "runbooks" {
  vector_bucket_name = aws_s3vectors_vector_bucket.runbooks.vector_bucket_name
  index_name         = "runbooks"
  data_type          = "float32"
  dimension          = local.embedding_dimensions
  distance_metric    = "cosine"

  metadata_configuration {
    non_filterable_metadata_keys = ["AMAZON_BEDROCK_TEXT", "AMAZON_BEDROCK_METADATA"]
  }
}

# ##############################
# Knowledge bases
# ##############################
# kb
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

# ds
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

  vector_ingestion_configuration {
    chunking_configuration {
      chunking_strategy = "NONE"
    }
  }
}

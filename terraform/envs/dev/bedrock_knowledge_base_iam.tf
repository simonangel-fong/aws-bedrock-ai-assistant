# knowledge_base_iam.tf

# ##############################
# IAM policy: knowledge base
# ##############################
# trust policy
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

# kb policy
data "aws_iam_policy_document" "kb" {
  statement {
    sid       = "EmbedText"
    actions   = ["bedrock:InvokeModel"]
    resources = [local.embedding_model_arn]
  }

  # statement {
  #   sid       = "Rerank"
  #   actions   = ["bedrock:Rerank"]
  #   resources = ["*"]
  # }

  # statement {
  #   sid       = "UseReranker"
  #   actions   = ["bedrock:InvokeModel"]
  #   resources = [local.reranker_model_arn]
  # }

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

# ##############################
# IAM Role: knowledge base
# ##############################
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

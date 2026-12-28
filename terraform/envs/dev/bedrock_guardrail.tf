# bedrock_guardrail.tf

locals {
  guardrail_profile_arn = "arn:aws:bedrock:${local.region}:${local.account_id}:guardrail-profile/ca.guardrail.v1:0"

  guardrail_harmful_filters = {
    HATE       = "HIGH"
    INSULTS    = "HIGH"
    SEXUAL     = "HIGH"
    VIOLENCE   = "HIGH"
    MISCONDUCT = "MEDIUM"
  }

  guardrail_secrets = ["AWS_ACCESS_KEY", "AWS_SECRET_KEY", "PASSWORD"]
  guardrail_pii     = ["EMAIL", "PHONE"]
}

# ##############################
# Guardrail
# ##############################
resource "aws_bedrock_guardrail" "main" {
  name                      = "${local.name_prefix}-guardrail"
  description               = "DevOps assistant: input and output filters."
  blocked_input_messaging   = "This question can't be answered. Remove any secrets or harmful content and try again."
  blocked_outputs_messaging = "The answer was blocked by the content filter. Try rephrasing the question."

  # cross region
  cross_region_config {
    guardrail_profile_identifier = local.guardrail_profile_arn
  }

  # Content policy
  content_policy_config {
    tier_config {
      tier_name = "STANDARD"
    }

    # prompt attack
    filters_config {
      type            = "PROMPT_ATTACK"
      input_strength  = "HIGH"
      output_strength = "NONE"
    }

    # harmful filters: SEXUAL, VIOLENCE, HATE, INSULTS, MISCONDUCT
    dynamic "filters_config" {
      for_each = local.guardrail_harmful_filters

      content {
        type            = filters_config.key
        input_strength  = filters_config.value
        output_strength = filters_config.value
      }
    }
  }

  # PII
  sensitive_information_policy_config {
    dynamic "pii_entities_config" {
      for_each = local.guardrail_secrets

      content {
        type   = pii_entities_config.value
        action = "BLOCK"
      }
    }

    dynamic "pii_entities_config" {
      for_each = local.guardrail_pii

      content {
        type           = pii_entities_config.value
        action         = "ANONYMIZE"
        input_enabled  = false
        output_enabled = true
      }
    }
  }
}

# guardrail version
resource "aws_bedrock_guardrail_version" "main" {
  guardrail_arn = aws_bedrock_guardrail.main.guardrail_arn
  description   = "Used by the chat backend."

  lifecycle {
    create_before_destroy = true
    replace_triggered_by  = [aws_bedrock_guardrail.main]
  }
}

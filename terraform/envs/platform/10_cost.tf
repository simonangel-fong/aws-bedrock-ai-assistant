# cost.tf

locals {
  cost_tags = ["Project", "iamPrincipal/Project"]
}

# ##############################
# Cost allocation tags
# ##############################
resource "aws_ce_cost_allocation_tag" "main" {
  for_each = toset(local.cost_tags)

  tag_key = each.value
  status  = "Active"
}

# ##############################
# Cost category
# ##############################
resource "aws_ce_cost_category" "project" {
  name         = local.project_name
  rule_version = "CostCategoryExpression.v1"

  rule {
    type  = "REGULAR"
    value = local.project_name

    rule {
      dynamic "or" {
        for_each = local.cost_tags

        content {
          tags {
            key           = or.value
            values        = [local.project_name]
            match_options = ["EQUALS"]
          }
        }
      }
    }
  }

  depends_on = [aws_ce_cost_allocation_tag.main]
}

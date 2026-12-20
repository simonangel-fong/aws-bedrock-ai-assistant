# providers.tf

# ##############################
# Terraform version
# ##############################
terraform {
  required_version = "~> 1.15"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }

  backend "s3" {}
}

# ##############################
# Providers
# ##############################
provider "aws" {
  region = local.region

  default_tags {
    tags = local.default_tags
  }
}

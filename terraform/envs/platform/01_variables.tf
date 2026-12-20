# variables.tf

variable "state_bucket_name" {
  description = "Name of the central Terraform state bucket. The CI roles get access to this project's keys in it."
  type        = string
}

# GitHub IDs
variable "github_owner_id" {
  description = "Numeric GitHub ID of the repository owner."
  type        = string
  default     = "64545430"

  validation {
    condition     = can(regex("^[0-9]+$", var.github_owner_id))
    error_message = "github_owner_id must be numeric."
  }
}

# GitHub repo id
variable "github_repo_id" {
  description = "Numeric GitHub ID of the repository."
  type        = string
  default     = "1204912088"

  validation {
    condition     = can(regex("^[0-9]+$", var.github_repo_id))
    error_message = "github_repo_id must be numeric."
  }
}

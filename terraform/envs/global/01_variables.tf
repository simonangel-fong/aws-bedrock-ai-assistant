variable "allowed_account_ids" {
  description = "AWS account IDs this root may be applied to. Guards against applying to the wrong account."
  type        = list(string)

  validation {
    condition     = length(var.allowed_account_ids) > 0 && alltrue([for id in var.allowed_account_ids : can(regex("^[0-9]{12}$", id))])
    error_message = "allowed_account_ids must contain at least one 12-digit AWS account ID."
  }
}

variable "state_bucket_name" {
  description = "Name of the central Terraform state bucket. The CI roles get access to this project's keys in it."
  type        = string
}

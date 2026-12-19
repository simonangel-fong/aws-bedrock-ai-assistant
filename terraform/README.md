# Terraform

Infrastructure for the assistant. All resources in `ca-central-1`.

## Layout

```
terraform/envs/
└── global/   # this repo's CI roles. Applied locally by an admin
```

`global` has `01_variables.tf`, `02_locals.tf`, `03_providers.tf` (versions, backend, provider) and two templates: `backend.config.example` and `terraform.tfvars.example`.

## State

Stored in the central state bucket (not managed by this repo) under `aws-bedrock-ai-assistant/global/terraform.tfstate`. Backend settings live in `backend.config`; the `backend "s3" {}` block in code is empty.

## Local use

Prerequisites:

1. Copy `backend.config.example` to `backend.config` (git-ignored) and set the bucket and region.
2. Copy `terraform.tfvars.example` to `terraform.tfvars` (git-ignored) and set `allowed_account_ids`.
3. Sign in with AWS credentials for that account. Never use long-lived keys.

```sh
terraform -chdir=terraform/envs/global init -backend-config=backend.config
terraform fmt -recursive terraform
terraform -chdir=terraform/envs/global validate
terraform -chdir=terraform/envs/global plan
```

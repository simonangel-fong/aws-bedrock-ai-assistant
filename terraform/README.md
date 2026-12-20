# Terraform

Infrastructure for the assistant. All resources in `ca-central-1`.

## Layout

```
terraform/envs/
├── global/   # this repo's CI roles. Applied by the pipeline after approval; first apply local
└── dev/      # development environment. Applied by CI (docs/ci-cd.md)
```

Each root has `01_variables.tf`, `02_locals.tf`, `03_providers.tf` (versions, backend, provider) and two templates: `backend.config.example` and `terraform.tfvars.example`. `global` also has `04_ci_roles.tf` and `05_outputs.tf`.

## State

Stored in the central state bucket (not managed by this repo), one key per root:

```
aws-bedrock-ai-assistant/global/terraform.tfstate
aws-bedrock-ai-assistant/dev/terraform.tfstate
```

Backend settings live in each root's `backend.config` locally, and in workflow `-backend-config` flags in CI. The `backend "s3" {}` block in code is empty.

## Local use

Prerequisites, in the root's folder:

1. Copy `backend.config.example` to `backend.config` (git-ignored) and set the bucket and region.
2. Copy `terraform.tfvars.example` to `terraform.tfvars` (git-ignored) and fill it in.
3. Sign in with AWS credentials for that account. Never use long-lived keys.

```sh
terraform -chdir=terraform/envs/global init -backend-config=backend.config
terraform fmt -recursive terraform
terraform -chdir=terraform/envs/global validate
terraform -chdir=terraform/envs/global plan
terraform -chdir=terraform/envs/global apply

terraform -chdir=terraform/envs/global output
```

Apply `global` locally only for the first apply (bootstrap) and for changes to `gh-global`. Otherwise both roots are applied by CI (docs/ci-cd.md).

# Terraform

[Back](../README.md)

- [Terraform](#terraform)
  - [IAM](#iam)
  - [Layout](#layout)
  - [Commands](#commands)
    - [Platform](#platform)
    - [dev](#dev)

---

## IAM

- **IAM roles**:
  - `gh-platform`: role to **manage platform level sources** appled by terraform **via GitHub**
  - `gh-dev`: role to **manage dev environment** sources appled by terraform **via GitHub**
  - `gh-eval`: role to **run the model evaluation workflow** via GitHub (`eval` environment)
  - `gh-plan`: read-only role to **plan** pull requests via GitHub
  - `bedrock-eval`: **service role** for Bedrock **evaluation jobs**. Can use any Bedrock model during development
- **Trust policy**:
  - each GitHub role can only be assumed from its own GitHub environment (`platform`, `dev`, `eval`)
  - `gh-plan` has no environment: it can only be assumed from a pull request run of this repo
- **Stand-alone policy**
  - `tf-remote-state`: allow to write state to remote bucket. One per role, limited to that root's state
  - platform-iam-mngt: allow to manage iam resource. gh-platform only: manages gh-dev and its policies, read-only on itself
  - `deploy, deploy-iam`: allow to deploy the dev environment. gh-dev only: all services except IAM; IAM limited to `<project>-dev-*`. Denied: other projects' tagged resources, other S3 buckets and state keys, account-wide settings, models outside Canada
  - `deny-data`: gh-plan only, on top of the AWS `ReadOnlyAccess` policy. Denied: chats, logs, users, other files, other Lambda functions
- Permissions boundary
  - `gh-dev-boundary`: upper limit for every role gh-dev creates (all services except IAM, same denies). gh-dev can't change or remove it

Changes to gh-platform itself, the evaluation roles, the plan role, the project bucket, the cost tracking and the alert topic and budget are applied locally by an admin, before merging.

---

## Layout

```
terraform/envs/
├── platform/   # this repo's CI roles. Applied by the pipeline after approval; first apply local
└── dev/        # development environment. Applied by CI (docs/ci-cd.md)
```
---

## Commands

### Platform

```sh
terraform -chdir=terraform/envs/platform init -backend-config=backend.config
terraform -chdir=terraform/envs/platform fmt && terraform -chdir=terraform/envs/platform validate
terraform -chdir=terraform/envs/platform plan

terraform -chdir=terraform/envs/platform apply --auto-approve

terraform -chdir=terraform/envs/platform output
```

### dev

```sh
terraform -chdir=terraform/envs/dev init -backend-config=backend.config
terraform -chdir=terraform/envs/dev fmt && terraform -chdir=terraform/envs/dev validate
terraform -chdir=terraform/envs/dev plan

terraform -chdir=terraform/envs/dev apply --auto-approve

terraform -chdir=terraform/envs/dev output
```

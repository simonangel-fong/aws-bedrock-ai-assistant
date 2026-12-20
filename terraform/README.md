# Terraform - Platform level

---

## IAM

- IAM roles:
  - gh-platform: role to manage platform level sources appled by terraform via GitHub
  - gh-dev: role to manage dev environment sources appled by terraform via GitHub
- Trust policy: each role can only be assumed from its own GitHub environment (`platform`, `dev`)
- Stand-alone policy
  - tf-remote-state: allow to write state to remote bucket. One per role, limited to that root's state
  - platform-iam-mngt: allow to manage iam resource. gh-platform only: manages gh-dev and its policies, read-only on itself

Changes to gh-platform itself are applied locally by an admin, before merging.

---

## Layout

```
terraform/envs/
├── platform/   # this repo's CI roles. Applied by the pipeline after approval; first apply local
└── dev/      # development environment. Applied by CI (docs/ci-cd.md)
```
---

## Commands

```sh
terraform -chdir=terraform/envs/platform init -backend-config=backend.config
terraform -chdir=terraform/envs/platform fmt && terraform -chdir=terraform/envs/platform validate
terraform -chdir=terraform/envs/platform plan

terraform -chdir=terraform/envs/platform apply --auto-approve

terraform -chdir=terraform/envs/platform output
```

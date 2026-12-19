# P0 Deployability: Phase Plan

|              |                                                                                                                                     |
| ------------ | ----------------------------------------------------------------------------------------------------------------------------------- |
| Status       | v0.3                                                                                                                                |
| Owner        | simonangel-fong                                                                                                                     |
| Last updated | 2026-12-19                                                                                                                          |
| Inputs       | [Development Plan](../development-plan.md), [System Design §8.2, §11, §12](../system-design.md), [Threat Model](../threat-model.md) |

---

## 1. Goal

A merge to `master` deploys through CI, with no stored AWS keys. **Milestone M0. Estimate: 3 days.**

Nothing feature-specific is built in P0.

**Reused, not built:**

| Existing                       | Use                                                                     |
| ------------------------------ | ----------------------------------------------------------------------- |
| Central Terraform state bucket | Key per environment: `aws-bedrock-ai-assistant/<env>/terraform.tfstate` |
| GitHub OIDC provider           | Looked up by `envs/global`. Never created or changed                    |

## 2. Tasks

| #   | Task                                                                                                       | Days | Verified by                                             | Status  |
| --- | ---------------------------------------------------------------------------------------------------------- | :--: | ------------------------------------------------------- | ------- |
| T1  | Repo tooling: `.gitignore`, `.gitattributes`, CODEOWNERS                                                   | 0.5  | Files committed                                         | Cleanup |
| T2  | Terraform layout: `envs/global`, state in the central bucket                                   | 0.5  | `init`/`plan` succeed                                  | To do   |
| T3  | Keyless CI/CD: CI roles, `envs/dev`, pre-commit checks, workflows, GitHub environments, branch protection, CI/CD guide | 1.5  | Merge applies `dev`. Other branches can't deploy (T-17) | To do   |
| T4  | M0 verification                                                                                            | 0.5  | Checklist in §5                                         | To do   |

**T1 cleanup** (the first version built too much):

- Delete the placeholder folders (`app/`, `config/`, `kb/`, `data/`, `eval/`, `web/`, `scripts/`, `docs/adr/`, `terraform/modules/`) and `tests/test_layout.py`. Each folder is created in the phase that first adds content.
- Remove the Python project (`pyproject.toml`, `uv.lock`, `.python-version`). It comes back in P1 with the first Lambda code.
- Remove `.pre-commit-config.yaml`. It comes back in T3, where `ci.yml` uses it.
- Remove `.terraform-version` (only tfenv reads it). The version is set by `required_version` and pinned in CI.
- Update the CODEOWNERS paths to System Design §11.
- Replace `terraform/bootstrap/` with `envs/global` (T3).

## 3. T2: Terraform layout

```
terraform/
└── envs/
    └── global/   # this repo's CI roles. Applied locally by an admin, never by CI
```

Each root has:

| File                       | Contents                                                                                             |
| -------------------------- | ---------------------------------------------------------------------------------------------------- |
| `terraform.tf`             | Terraform `~> 1.15`, AWS provider `~> 6.75`, empty `backend "s3" {}`                                 |
| `providers.tf`             | Region, `allowed_account_ids`, default tags                                                          |
| `locals.tf`                | Fixed project values: project name, GitHub repository, region                                        |
| `variables.tf`             | `allowed_account_ids` only                                                                           |
| `terraform.tfvars.example` | Template for the git-ignored `terraform.tfvars` (account ID). CI passes `TF_VAR_allowed_account_ids` |
| `backend.config.example`   | Template for the git-ignored `backend.config`: bucket, key, region, locking                          |

Backend settings aren't in code: locally they come from each root's `backend.config`, and in CI from the `TF_STATE_BUCKET` and `TF_STATE_REGION` variables plus the root's key. `envs/dev` is added in T3 as the root `deploy.yml` applies; it has no resources in P0. `envs/demo` is added in P1, before the first milestone demo (M1). `modules/` is created in P1 with the first module.

## 4. T3: Keyless CI/CD

**CI roles (`envs/global`)**

| Role        | Trusted `sub`                         | Can                                                                 | Can't                                                                                        |
| ----------- | ------------------------------------- | ------------------------------------------------------------------- | -------------------------------------------------------------------------------------------- |
| `gh-plan`   | `repo:<owner>/<repo>:pull_request`    | Read `dev` state, describe resources                                | Write state (runs `plan -lock=false`). Read data                                             |
| `gh-deploy` | `repo:<owner>/<repo>:environment:dev` | Read/write `dev` state. Manage project resources, widened per phase | Act outside `ca-central-1`/`ca-west-1`. Change CI roles, the OIDC provider or `global` state |

A job with `environment: dev` gets an environment `sub`, not a branch ref. The `master`-only rule is set on the GitHub environment.

**Workflows**

| Workflow      | Trigger           | Does                                                                  |
| ------------- | ----------------- | --------------------------------------------------------------------- |
| `ci.yml`      | Pull request      | pre-commit, `validate` per root, `plan` for `dev` posted to the PR    |
| `deploy.yml`  | Merge to `master` | `plan` and `apply` via `gh-deploy`. One run at a time per environment |
| `destroy.yml` | Manual            | Destroys `dev` after a typed confirmation                             |

`envs/global` is checked by CI but never planned or applied by it.

**GitHub settings**

| Setting           | Value                                                                                          |
| ----------------- | ---------------------------------------------------------------------------------------------- |
| Variables         | `AWS_PLAN_ROLE_ARN`, `AWS_DEPLOY_ROLE_ARN`, `AWS_REGION`, `TF_STATE_BUCKET`, `TF_STATE_REGION` |
| Environments      | `dev`: deployment branch `master` only                                                         |
| Branch protection | PR required, `ci.yml` checks required, no force push                                           |
| Secrets           | No AWS keys                                                                                    |

No required approval: GitHub doesn't allow approving your own PR. Accepted for a single maintainer (Threat Model T-17).

## 5. M0 checklist

- [ ] PR: `ci.yml` green, plan posted for `dev`
- [ ] Merge: `deploy.yml` applies `dev` via `gh-deploy`
- [ ] Another branch, or a job without `environment:`, can't assume `gh-deploy`
- [ ] `gh-plan` can't write state
- [ ] `destroy.yml` destroys `dev`; re-apply succeeds
- [ ] No AWS keys in repository or environment secrets

## 6. Risks

| Risk                                                          | Response                                                        |
| ------------------------------------------------------------- | --------------------------------------------------------------- |
| Least-privilege deploy policy takes too long                  | Time-box to half a day. Tighten later with an issue             |
| Central bucket's policy or KMS key blocks the roles           | Grant access in the central infrastructure that owns the bucket |
| Existing OIDC provider lacks the `sts.amazonaws.com` audience | Add it in the central infrastructure                            |

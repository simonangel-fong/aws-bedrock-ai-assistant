# CI/CD Guide

GitHub Actions deploys Terraform with short-lived credentials from the account's GitHub OIDC provider. No AWS keys are stored in GitHub.

## Pipeline

One workflow, [`terraform.yml`](../.github/workflows/terraform.yml). Jobs run by event:

| Event                       | Jobs                                                                                  | Role                     |
| --------------------------- | ------------------------------------------------------------------------------------- | ------------------------ |
| Pull request to `master`    | `checks` (pre-commit, `validate`) → `plan` for `dev` and `global` (job summary)       | `gh-plan`                |
| Push to `master`            | `checks` → `apply-global` if `envs/global` changed (waits for approval) → `apply-dev` | `gh-global`, `gh-deploy` |
| Manual, typed "destroy dev" | `destroy-dev`                                                                         | `gh-deploy`              |

Review the `global` plan in the pull request before approving `apply-global`.

## CI roles (`terraform/envs/global`)

| Role        | Trusted token `sub`                      | Permissions                                                                          |
| ----------- | ---------------------------------------- | ------------------------------------------------------------------------------------ |
| `gh-plan`   | `repo:<owner>/<repo>:pull_request`       | Read `dev` and `global` state, CI role definitions, OIDC provider                    |
| `gh-deploy` | `repo:<owner>/<repo>:environment:dev`    | Read and write `dev` state and lock. Deploy permissions added per phase              |
| `gh-global` | `repo:<owner>/<repo>:environment:global` | Read and write `global` state. Manage `gh-plan` and `gh-deploy`. Read-only on itself |

`gh-global` can't change itself, so the pipeline can never widen its own permissions. Changes to `gh-global` are applied locally by an admin (break-glass). Because `gh-global` controls `gh-deploy`'s permissions, the `global` environment requires approval.

## Setup

1. **First apply of `envs/global`, locally** (bootstrap: `gh-global` can't create itself). See [terraform/README.md](../terraform/README.md). Note the three role ARN outputs.
2. GitHub → Settings → Secrets and variables → Actions → **Variables**:

   | Variable              | Value                       |
   | --------------------- | --------------------------- |
   | `AWS_ACCOUNT_ID`      | Target AWS account ID       |
   | `AWS_REGION`          | `ca-central-1`              |
   | `AWS_PLAN_ROLE_ARN`   | Output `gh_plan_role_arn`   |
   | `AWS_DEPLOY_ROLE_ARN` | Output `gh_deploy_role_arn` |
   | `AWS_GLOBAL_ROLE_ARN` | Output `gh_global_role_arn` |
   | `TF_STATE_BUCKET`     | Central state bucket name   |
   | `TF_STATE_REGION`     | Central state bucket region |

3. GitHub → Settings → **Environments**:
   - `dev`: deployment branches `master` only.
   - `global`: deployment branches `master` only, required reviewer (yourself).
4. GitHub → Settings → Branches → rule for **`master`**: require a pull request, require the `checks`, `plan (dev)` and `plan (global)` status checks, block force pushes. No required approval on PRs (a single maintainer can't approve their own PR).
5. Confirm no AWS access keys exist in repository or environment secrets.

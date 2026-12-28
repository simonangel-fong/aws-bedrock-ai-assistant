# CI/CD Pipelines with GitHub Actions

[Back](../README.md)

- [CI/CD Pipelines with GitHub Actions](#cicd-pipelines-with-github-actions)
  - [Pipelines](#pipelines)
    - [Code quality check](#code-quality-check)
    - [Terraform plan](#terraform-plan)
    - [Terraform apply](#terraform-apply)
    - [Terraform destroy](#terraform-destroy)
    - [Retrieval evaluation](#retrieval-evaluation)
    - [Prompt optimization](#prompt-optimization)
    - [Generation evaluation](#generation-evaluation)
  - [AWS Role for GitHub pipelines](#aws-role-for-github-pipelines)
  - [GitHub Setup](#github-setup)
    - [Environment](#environment)
    - [Variables \& Secrets](#variables--secrets)
    - [Repo rules](#repo-rules)
  - [Git action](#git-action)
    - [Commit](#commit)
    - [Create PR](#create-pr)
    - [Trigger workflow run manually](#trigger-workflow-run-manually)

---

## Pipelines

### Code quality check

Name: ci-code-check
Trigger event:
- pr on master
- push on master
- workflow_dispatch
Permission: read
Jobs:
- checkout
- pre-commit
- terraform fmt
- terraform validate
- python lint
- unit tests

---

### Terraform plan

Name: ci-terraform-plan
Trigger event:
- pr on master, from this repo only (forks get no AWS access)
Permission: contents read, id-token write (AWS OIDC)
Concurrency:
- a new push to the pr cancels the running plan
Jobs:
   changes:
   - checkout
   - check which roots changed: same rules as the apply, or both if this workflow changed
   plan: one job per changed root
   - checkout
   - aws oidc plan-role (read-only)
   - terraform plan, without state lock
   - show the plan in the run summary (public), with a warning if resources are destroyed or replaced

Not a required check yet.

![pipeline_tf_plan](./images/pipeline_tf_plan.png)

---

### Terraform apply

Name: cd-terraform-apply
Trigger event:
- push on master branch and terraform/, app/, web/ or sample-data/runbooks/: applies only the roots that changed
- workflow_dispatch: applies both roots, for example after a failed or cancelled run
Permission: contents read, id-token write (AWS OIDC)
Concurrency:
- cancel-in-progress: false
Jobs:
   changes:
   - checkout
   - check which roots changed (separate job, so it runs before the platform approval)
   platform-level: if terraform/envs/platform changed, after approval
   - checkout
   - aws oidc platform-role
   - terraform plan
   - save plan artifact (text only: the repo is public)
   - terraform apply
   dev-env: if terraform/envs/dev, app/, web/ or sample-data/runbooks/ changed, and platform-level completed or skipped
   - checkout
   - aws oidc dev-role
   - terraform plan
   - save plan artifact (text only: the repo is public)
   - terraform apply (includes the backend, the UI and the runbooks)
   - index runbooks in the knowledge base
   - check deploy: web page, API sign-in, cited answer, blocked question, logs. A failure fails the run, no automatic rollback

---

### Terraform destroy

Name: cd-terraform-destroy
Trigger event:
- workflow_dispatch, with typed confirmation `destroy dev`
Permission: contents read, id-token write (AWS OIDC)
Concurrency:
- cancel-in-progress: false
Jobs:
   dev-env:
   - checkout
   - aws oidc dev-role
   - terraform plan -destroy
   - save plan artifact (text only: the repo is public)
   - terraform apply (the saved destroy plan)

---

### Retrieval evaluation

Name: eval-retrieval
Trigger event:
- workflow_dispatch, with the search method (default, reranker or both)
Permission: contents read, id-token write (AWS OIDC)
Concurrency:
- cancel-in-progress: false
Jobs:
   evaluate:
   - checkout
   - aws oidc eval-role
   - upload the dataset and start one Bedrock evaluation job per method
   - wait and download the results
   - compare the scores in the run summary
   - save results artifact (synthetic data only: the repo is public)

---

### Prompt optimization

Name: prompt-optimization
Trigger event:
- workflow_dispatch, with the model (default all)
Permission: contents read, id-token write (AWS OIDC)
Concurrency:
- cancel-in-progress: false
Jobs:
   optimize:
   - checkout
   - aws oidc eval-role
   - upload the input file and start the Bedrock optimization job
   - wait and download the results
   - compare the current and optimized prompts in the run summary
   - save results artifact with the prompts (synthetic data only: the repo is public)

---

### Generation evaluation

Name: eval-generation
Trigger event:
- workflow_dispatch, with the model + prompt combination (default all)
Permission: contents read, id-token write (AWS OIDC)
Concurrency:
- cancel-in-progress: false
Jobs:
   evaluate:
   - checkout
   - aws oidc eval-role
   - generate the answers with the app's code
   - start one Bedrock evaluation job per combination
   - wait and download the results
   - compare the scores and the cost in the run summary
   - save results artifact (synthetic data only: the repo is public)

---

## AWS Role for GitHub pipelines

| Role          | Description                                |
| ------------- | ------------------------------------------ |
| `gh-platform` | Role to apply resources at platform level  |
| `gh-dev`      | Role to apply resources in dev environment |
| `gh-eval`     | Role to run the model evaluation           |
| `gh-plan`     | Read-only role to plan pull requests       |

---

## GitHub Setup

### Environment

| Environment | Description                                |
| ----------- | ------------------------------------------ |
| `platform`  | Environment for workflow at platform level |
| `dev`       | Environment for workflow for dev           |
| `eval`      | Environment for model evaluation           |

- Setup command (gh cli)

```sh
REPO=simonangel-fong/aws-bedrock-ai-assistant
ME=$(gh api user --jq .id)

# ##############################
# create environment: dev
# ##############################
gh api -X PUT repos/$REPO/environments/dev --input - <<'EOF'
{"deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}
EOF

# adds a rule: apply environment to master branch
gh api -X POST repos/$REPO/environments/dev/deployment-branch-policies -f name=master -f type=branch

# ##############################
# create environment: platform + required reviewer for approval
# ##############################
gh api -X PUT repos/$REPO/environments/platform --input - <<EOF
{"reviewers": [{"type": "User", "id": $ME}],
 "deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}
EOF

# create a rule: apply to master
gh api -X POST repos/$REPO/environments/platform/deployment-branch-policies -f name=master -f type=branch

# ##############################
# create environment: eval
# Before the first run: GitHub would create it without the master rule.
# ##############################
gh api -X PUT repos/$REPO/environments/eval --input - <<'EOF'
{"deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}
EOF

# create a rule: apply to master
gh api -X POST repos/$REPO/environments/eval/deployment-branch-policies -f name=master -f type=branch
```

---

### Variables & Secrets

| Variable                | Value                          | Environment |
| ----------------------- | ------------------------------ | ----------- |
| `AWS_ACCOUNT_ID`        | Target AWS account ID          |             |
| `AWS_REGION`            | `ca-central-1`                 |             |
| `TF_STATE_BUCKET`       | Central state bucket name      |             |
| `TF_STATE_REGION`       | Central state bucket region    |             |
| `AWS_ROLE_PLAN_ARN`     | Output `gh_role_plan_arn`      |             |
| `AWS_ROLE_PLATFORM_ARN` | Output `gh_role_platform_arn`  | `platform`  |
| `AWS_ROLE_DEV_ARN`      | Output `gh_role_dev_arn`       | `dev`       |
| `AWS_ROLE_EVAL_ARN`     | Output `gh_role_eval_arn`      | `eval`      |
| `BEDROCK_ROLE_EVAL_ARN` | Output `bedrock_role_eval_arn` | `eval`      |
| `PROJECT_BUCKET`        | Output `project_bucket_name`   | `eval`      |

- Setup command (gh cli)

```sh
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
AWS_REGION=ca-central-1
TF_STATE_BUCKET=""
TF_STATE_REGION=ca-central-1

gh variable set AWS_ACCOUNT_ID      --body "$AWS_ACCOUNT_ID"
gh variable set AWS_REGION          --body "$AWS_REGION"
gh variable set TF_STATE_BUCKET     --body "$TF_STATE_BUCKET"
gh variable set TF_STATE_REGION     --body "$TF_STATE_REGION"
gh variable set AWS_ROLE_PLAN_ARN   --body "$(terraform -chdir=terraform/envs/platform output -raw gh_role_plan_arn)"

# env: platform
TF_PLATFORM=terraform/envs/platform
gh variable set AWS_ROLE_PLATFORM_ARN --env platform --body "$(terraform -chdir=$TF_PLATFORM output -raw gh_role_platform_arn)"

# env: dev (this role is also an output of the platform root)
gh variable set AWS_ROLE_DEV_ARN --env dev --body "$(terraform -chdir=$TF_PLATFORM output -raw gh_role_dev_arn)"

# env: eval
gh variable set AWS_ROLE_EVAL_ARN     --env eval --body "$(terraform -chdir=$TF_PLATFORM output -raw gh_role_eval_arn)"
gh variable set BEDROCK_ROLE_EVAL_ARN --env eval --body "$(terraform -chdir=$TF_PLATFORM output -raw bedrock_role_eval_arn)"
gh variable set PROJECT_BUCKET        --env eval --body "$(terraform -chdir=$TF_PLATFORM output -raw project_bucket_name)"

# confirm
gh variable list
gh variable list --env eval
gh variable list --env dev
gh variable list --env platform
```

- GitHub secrets: only the Cloudflare token, AWS access uses OIDC

| Secret                 | Token permissions on `arguswatcher.net` | Scope                     |
| ---------------------- | --------------------------------------- | ------------------------- |
| `CLOUDFLARE_API_TOKEN` | DNS read                                | repository, for PR plans  |
| `CLOUDFLARE_API_TOKEN` | DNS edit                                | `dev`, for apply, destroy |

```sh
gh variable set CLOUDFLARE_ZONE_ID            # zone ID, not a secret
gh secret set CLOUDFLARE_API_TOKEN            # read-only token
gh secret set CLOUDFLARE_API_TOKEN --env dev  # edit token
```

---

### Repo rules

```sh
# create branch protection
gh api -X PUT repos/$REPO/branches/master/protection --input - <<'EOF'
{
  "required_status_checks": {"strict": true, "contexts": ["code-check"]},
  "enforce_admins": true,
  "required_pull_request_reviews": {"required_approving_review_count": 0},
  "restrictions": null,
  "allow_force_pushes": false,
  "allow_deletions": false
}
EOF
```

---

## Git action

### Commit

```sh
git fetch origin
git switch origin/master

# pre-commit
pre-commit run --all-files --show-diff-on-failure

# commit
git add .
git commit -m "debug cicd workflow"

git push -u origin
```

---

### Create PR

- PR

```sh
# open PR
gh pr create   \
   --base master  \
   --head ai-assistant  \
   --title "debug document" \
   --body "debug document"

# check the CI status
gh pr checks --watch

# get the id of the recent GitHub Actions workflow run
gh run list --workflow ci-terraform-plan.yml --limit 1 --json databaseId --jq '.[0].databaseId'
# <run_id>

# get the summary page for a GitHub Actions workflow run
gh run view --web "<run_id>"

# merge
gh pr merge --squash
```

---

### Trigger workflow run manually

- Check code check workflow

```sh
# run code check run
gh workflow run ci-code-check.yml

# get run status
gh run list --workflow="ci-code-check.yml"

# Watch the specific run until it completes
gh run watch <run-id>
```

```sh
# manually run apply
gh workflow run cd-terraform-apply.yml --ref master

# get run id
RUN=$(gh run list --workflow cd-terraform-apply.yml --event workflow_dispatch --limit 1 --json databaseId --jq '.[0].databaseId')

gh run watch "$RUN"
```

- Destroy

```sh
# run destroy workflow manually
gh workflow run cd-terraform-destroy.yml --ref master -f destroy_dev="destroy dev"

# get run id
RUN=$(gh run list --workflow cd-terraform-destroy.yml --event workflow_dispatch --limit 1 --json databaseId --jq '.[0].databaseId')

gh run watch "$RUN"

# get status
gh run list --workflow="cd-terraform-destroy.yml"
```

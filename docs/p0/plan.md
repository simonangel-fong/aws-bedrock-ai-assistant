# P0 Foundation: Phase Plan

|              |                                                                                                                                                                                          |
| ------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Status       | v0.1                                                                                                                                                                                     |
| Owner        | simonangel-fong                                                                                                                                                                          |
| Last updated | 2026-12-19                                                                                                                                                                               |
| Phase        | P0 Foundation (W1, 5 working days)                                                                                                                                                       |
| Milestone    | **M0**: foundation deployed by CI, and fully destroyable                                                                                                                                 |
| Inputs       | [Development Plan §3](../development-plan.md), [System Design §7–§8, §11–§14](../system-design.md), [Threat Model](../threat-model.md), [Showcase Deployment](../showcase-deployment.md) |

---

## 1. Goal and scope

By the end of W1, a merge to `master` deploys the foundation to `demo` through CI with no stored AWS keys, and `terraform destroy` removes all of it cleanly.

**In scope:** repo layout, Terraform state and environment root, CI/CD with GitHub OIDC, KMS keys, the two S3 buckets, the network, the budget, three ADRs.

**Out of scope (later phases):** Cognito, API Gateway, Lambdas, DynamoDB tables (P2–P3), Firehose (P2), Bedrock resources (P1, P3, P4), CloudFront (P6), residency check (P3), release manifest (P5).

**Exit criteria (M0)**

| #   | Evidence                                                                                              |
| --- | ----------------------------------------------------------------------------------------------------- |
| E1  | A PR runs `ci.yml` green: fmt, validate, plan, lint, unit tests, checkov, ADR-link check              |
| E2  | A merge to `master` runs `deploy.yml` and applies `demo` through the OIDC role. No AWS keys in GitHub |
| E3  | `terraform destroy` on `demo` succeeds with nothing left behind (state bucket and bootstrap excepted) |
| E4  | A test plan with `object_lock_mode = "COMPLIANCE"` in `demo` is rejected by CI                        |
| E5  | ADR-003, ADR-005 and ADR-008 merged                                                                   |
| E6  | VPC endpoint availability in `ca-central-1` checked and recorded                                      |

## 2. Day 0: before coding

These have lead time and must start first.

| Action                                                                                         | Why                                                  |
| ---------------------------------------------------------------------------------------------- | ---------------------------------------------------- |
| **Request Bedrock model access for every P1 candidate** in `ca-central-1` (and `ca-west-1`)    | Schedule risk: approval delays slip P1 (Dev Plan §9) |
| Confirm the AWS account, an admin profile for bootstrap, and the account's free-tier status    | Bootstrap runs locally once                          |
| Create GitHub labels `phase:P0`…`phase:P7`, milestones M0–M7, and one issue per task in §4     | Tracking (Dev Plan §6)                               |
| Decide the project name prefix (used in bucket names, e.g. `<project>-app`, `<project>-audit`) | Bucket names are global and hard to change later     |

## 3. Design decisions for this phase

### 3.1 Bootstrap root (chicken and egg)

The state bucket and the OIDC deploy role can't be created by the pipeline that depends on them. They live in a separate root, `terraform/bootstrap/`, applied **once, locally**, by an admin:

| Resource                            | Notes                                                                                                                              |
| ----------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| S3 state bucket `<project>-tfstate` | Versioning, SSE-KMS, public access block, TLS-only bucket policy, access limited to the deploy and plan roles and the admin (T-19) |
| KMS key `kms-tfstate`               | Separate from `kms-phi` and `kms-internal`, so destroying `demo` never touches state                                               |
| GitHub OIDC identity provider       | `token.actions.githubusercontent.com`, audience `sts.amazonaws.com`                                                                |
| IAM role `gh-deploy`                | Trust: `sub = repo:simonangel-fong/aws-bedrock-ai-assistant:ref:refs/heads/master` only (T-17)                                     |
| IAM role `gh-plan`                  | Trust: `sub = repo:…:pull_request`. Read-only (`ReadOnlyAccess` scoped down + state read). See §3.2                                |

Bootstrap keeps its own state in the same bucket under `bootstrap/` after a one-time migration from local state. Locking uses the S3 backend's native lockfile (`use_lockfile = true`, Terraform ≥ 1.10), so no DynamoDB lock table is needed.

### 3.2 Gap in the development plan: credentials for `plan` on PRs

The development plan limits the deploy role to `master`, but CI also runs `terraform plan` on pull requests, which needs AWS credentials. Proposed fix: a second, **read-only** `gh-plan` role assumable from `pull_request` events. It can read state and describe resources, but can't write anything. This keeps T-17 intact: an unmerged PR can never change infrastructure. Record it in the CI/CD guide (and in ADR-003 or a short note, if a separate ADR feels excessive).

Caveat: a PR from a fork doesn't get an OIDC token. That's acceptable for a solo repo.

### 3.3 Build modules with the showcase toggles from day one

[Showcase Deployment §9](../showcase-deployment.md) adds an always-on low-cost environment that differs only by variables. P0 deploys only `demo`, but the modules built now should take these variables so `showcase` doesn't need a refactor later:

| Variable                    | Module   | `demo` value             |
| --------------------------- | -------- | ------------------------ |
| `enable_vpc`                | network  | `true`                   |
| `use_customer_managed_keys` | data     | `true`                   |
| `bucket_layout`             | data     | `split`                  |
| `object_lock_mode`          | audit    | `GOVERNANCE`             |
| `audit_retention_days`      | audit    | `1`                      |
| `log_retention_days`        | (shared) | `90`                     |
| `monthly_budget_usd`        | budget   | low dev value, e.g. `20` |

Keep `showcase` itself out of P0. Only the variable surface is in scope.

### 3.4 Compliance-mode guard: two layers

Compliance-mode Object Lock in `demo` would make the bucket undeletable for 7 years (System Design §16), so the guard has two independent layers:

1. **Terraform variable validation** in the audit module: `object_lock_mode == "COMPLIANCE"` is only valid when `environment == "prod"`. This fails at `plan`, locally or in CI.
2. **CI policy check** on the plan JSON (`terraform show -json`): fail if any `aws_s3_bucket_object_lock_configuration` has `mode = COMPLIANCE` and the environment isn't `prod`. Implement as a custom checkov policy or a small Python script under `scripts/ci/`, with a unit test using a fixture plan.

### 3.5 Destroyability

`demo` must be fully destroyable (M0). Things that block destroy, and how they're handled:

| Blocker                                  | Handling                                                                                                                                        |
| ---------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| Non-empty, versioned buckets             | `force_destroy = true` in `demo` only (variable, default `false`)                                                                               |
| Object Lock retention on audit objects   | Governance mode, 1-day retention. The destroy job uses a principal allowed `s3:BypassGovernanceRetention`, or waits a day. Test this explicitly |
| Explicit delete deny on the audit bucket | The deny exempts the deploy role **only** when `environment != "prod"`. Document this as an accepted `demo` deviation in ADR-008                |
| KMS keys                                 | Deletion window set to the 7-day minimum in `demo`                                                                                              |

## 4. Work breakdown

Ordered by dependency. Estimates in days for one developer.

| #   | Task                                                                                                                                                                                                               |   Est.    | Depends on | Output                      |
| --- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | :-------: | :--------: | --------------------------- |
| T1  | Restructure the repo to System Design §11. Add `CODEOWNERS`, `pyproject.toml` (ruff, pytest), `.pre-commit-config.yaml`, `.terraform-version`. Rewrite `terraform/README` (the current one points at `infra/demo`) |    0.5    |     –      | Repo skeleton               |
| T2  | `terraform/bootstrap/`: state bucket, `kms-tfstate`, OIDC provider, `gh-deploy` and `gh-plan` roles (§3.1–§3.2). Apply locally, migrate state                                                                      |    0.5    |     T1     | Remote state, OIDC roles    |
| T3  | `terraform/envs/demo/`: backend config, providers (`ca-central-1`, default tags), variables, module stubs for `network`, `identity`, `api`, `lambda`, `data`, `bedrock`, `audit`, `observability`                  |    0.5    |     T2     | Working `init/plan/apply`   |
| T4  | `ci.yml` on PR: `terraform fmt -check`, `validate`, `plan` (via `gh-plan`, plan posted to the PR), ruff, pytest, checkov, ADR-link check                                                                           |   0.75    |     T3     | `ci.yml`                    |
| T5  | `deploy.yml` on push to `master`: plan + apply via `gh-deploy`, GitHub environment `demo`. `destroy.yml` (manual dispatch) for teardown                                                                            |   0.25    |     T4     | Keyless deploy and teardown |
| T6  | Branch protection on `master`: PR required, required checks from T4, no force push, linear history (squash)                                                                                                        |    0.1    |     T4     | Protected branch            |
| T7  | `data` and `audit` modules: `kms-phi`, `kms-internal` (rotation on, key policies), `<project>-app` and `<project>-audit` buckets with folder-scoped policies (§5)                                                  |    1.0    |     T3     | Storage foundation          |
| T8  | Compliance-mode guard: variable validation + CI plan check + unit test (§3.4)                                                                                                                                      |   0.25    |   T4, T7   | Safety check                |
| T9  | Check VPC endpoint availability in `ca-central-1` (§6). Then `network` module: VPC, private subnets in 2 AZs, gateway + interface endpoints, endpoint security group, no IGW/NAT                                   |   0.75    |     T3     | Network                     |
| T10 | `observability` module (budget part): monthly AWS Budget with a low threshold and email alerts                                                                                                                     |    0.1    |     T3     | Cost guard                  |
| T11 | ADR template, `docs/adr/` index, ADR-003, ADR-005, ADR-008                                                                                                                                                         |    0.5    |   T7, T9   | ADRs                        |
| T12 | M0 verification: run §7 end to end, then destroy and re-apply once                                                                                                                                                 |   0.25    |    all     | M0 evidence                 |
|     | **Total**                                                                                                                                                                                                          | **≈ 5.5** |            |                             |

The total is slightly over 5 days. If it slips, T10 and the ADR polish in T11 are the first to compress; T8 and T12 are not.

### Suggested day plan

| Day | Work                                                             |
| --- | ---------------------------------------------------------------- |
| Mon | Day 0 actions, T1, T2, T3                                        |
| Tue | T4, T5, T6. First green PR and first CI apply of an empty `demo` |
| Wed | T7, T8                                                           |
| Thu | T9, T10                                                          |
| Fri | T11, T12                                                         |

Getting CI working on Tuesday, before any real resources exist, means every later module is deployed by CI from the start. That's DoD item 3 in the development plan.

## 5. Resource details

### 5.1 KMS

| Key            | Key policy grants (P0)                                                   | Later grants                       |
| -------------- | ------------------------------------------------------------------------ | ---------------------------------- |
| `kms-phi`      | Account admin, `gh-deploy` (manage). S3 service use for the audit bucket | Chat/audit Lambdas, Firehose (P2+) |
| `kms-internal` | Account admin, `gh-deploy` (manage). S3 and CloudWatch Logs service use  | CloudFront OAC decrypt (P6)        |

Rotation enabled on both. Key policies are written so later phases add grants by role ARN, not by widening to the account.

### 5.2 S3 buckets

| Setting             | `<project>-app`                                                                                                                                         | `<project>-audit`                                                                                                                                                                           |
| ------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Versioning          | On                                                                                                                                                      | On (required by Object Lock)                                                                                                                                                                |
| Default encryption  | SSE-KMS `kms-internal`, bucket key on                                                                                                                   | SSE-KMS `kms-phi`, bucket key on                                                                                                                                                            |
| Public access block | All four on                                                                                                                                             | All four on                                                                                                                                                                                 |
| Object Lock         | –                                                                                                                                                       | Enabled at creation. Default retention from variables (`GOVERNANCE`, 1 day in `demo`)                                                                                                       |
| Bucket policy       | TLS only. Deny non-KMS uploads. Folder statements (`web/`, `runbooks/`, `reports/`, `athena-results/`) as placeholders scoped to principals added later | TLS only. Deny `DeleteObject*`, `PutBucketObjectLockConfiguration` and `DeleteBucket` for all principals except as in §3.5. Folder statements for `audit/`, `invocation-logs/`, `evidence/` |
| Lifecycle           | `web/` noncurrent expire 30 d. `athena-results/` expire 1 d                                                                                             | Glacier Deep Archive at 90 d. Expire after retention                                                                                                                                        |
| Access logging      | Optional for MVP. Decide in ADR-008                                                                                                                     | Optional for MVP. Decide in ADR-008                                                                                                                                                         |

Folder policy statements that reference roles not yet created (Lambdas, Firehose) are added in the phase that creates them. P0 sets the structure and the deny statements.

### 5.3 Network

- VPC `/16` in `ca-central-1`, private subnets in two AZs. No internet gateway, no NAT, no public subnets.
- Gateway endpoints: S3, DynamoDB (free).
- Interface endpoints (System Design §8.3): Bedrock runtime, Bedrock agent runtime, Firehose, CloudWatch Logs, Athena, KMS, SNS. Private DNS on, one security group allowing 443 from the Lambda security group only.
- Endpoint policies: restrict where practical (e.g. the S3 gateway endpoint limited to the project's buckets).
- VPC flow logs to CloudWatch Logs (`kms-internal`), retention from `log_retention_days`.

**Cost note:** about 7 interface endpoints × 2 AZs are billed hourly and are the largest idle cost in `demo`. Destroy `demo` when idle. Consider a variable that deploys interface endpoints in one AZ while developing.

## 6. Verify early: VPC endpoint availability

Do this on Thursday morning, before writing the network module. Check each service in `ca-central-1` (e.g. `aws ec2 describe-vpc-endpoint-services --region ca-central-1`) and record the result in ADR-005:

| Service               | Endpoint service name                              | Available? | Fallback if missing                                                                                               |
| --------------------- | -------------------------------------------------- | :--------: | ----------------------------------------------------------------------------------------------------------------- |
| Bedrock runtime       | `com.amazonaws.ca-central-1.bedrock-runtime`       |            | Blocker: escalate, re-plan                                                                                        |
| Bedrock agent runtime | `com.amazonaws.ca-central-1.bedrock-agent-runtime` |            | Blocker for DevOps KB retrieval in VPC                                                                            |
| Firehose              | `com.amazonaws.ca-central-1.kinesis-firehose`      |            | Direct S3 write fallback (P2)                                                                                     |
| CloudWatch Logs       | `com.amazonaws.ca-central-1.logs`                  |            | –                                                                                                                 |
| Athena                | `com.amazonaws.ca-central-1.athena`                |            | Query results carry PHI, so moving the audit Lambda out of the VPC is a deviation. Record it in ADR-005 if needed |
| KMS                   | `com.amazonaws.ca-central-1.kms`                   |            | –                                                                                                                 |
| SNS                   | `com.amazonaws.ca-central-1.sns`                   |            | –                                                                                                                 |
| S3 (gateway)          | `com.amazonaws.ca-central-1.s3`                    |            | –                                                                                                                 |
| DynamoDB (gateway)    | `com.amazonaws.ca-central-1.dynamodb`              |            | –                                                                                                                 |

Also check which AZs each interface endpoint supports, so the two private subnets land in AZs that all endpoints cover.

## 7. CI/CD details

### 7.1 `ci.yml` (pull requests)

| Job         | Steps                                                                                                                                                                    | Blocking |
| ----------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | :------: |
| `terraform` | `fmt -check -recursive`, `init`, `validate`, `plan -out` via `gh-plan`, plan summary as a PR comment, compliance-mode check (§3.4)                                       |   Yes    |
| `python`    | `ruff check`, `ruff format --check`, `pytest` (starts with the guard-script tests)                                                                                       |   Yes    |
| `checkov`   | `checkov -d terraform/`. Skips are allowed only inline with a reason                                                                                                     |   Yes    |
| `adr-link`  | If the PR touches `config/profiles/`, `config/prompts/`, `config/guardrails/` or `terraform/modules/bedrock/`, the PR body must link `docs/adr/ADR-NNN-*.md` that exists |   Yes    |

Permissions: `id-token: write`, `contents: read`, `pull-requests: write` (for the plan comment) only. Pin third-party actions to a commit SHA.

### 7.2 `deploy.yml` (push to `master`) and `destroy.yml` (manual)

- `deploy.yml`: `init` → `plan` → `apply` via `gh-deploy`, GitHub environment `demo`. Concurrency group so two applies never overlap.
- `destroy.yml`: `workflow_dispatch` with a typed confirmation input, environment `demo` only. Refuses to run for `prod`.
- The residency check (P3), KB sync (P4) and release manifest (P5) slot into `deploy.yml` later; leave named placeholder steps.

### 7.3 `gh-deploy` permissions

Start from the services Terraform manages in P0 (S3, KMS, EC2/VPC, IAM for service roles, Budgets, CloudWatch Logs), scoped to the project's name prefix where the service supports it. Add an explicit deny on `bedrock:*` outside `ca-central-1` and `ca-west-1`. Widen per phase as modules are added, rather than starting with `AdministratorAccess`. If that slows P0 too much, accept broader permissions temporarily and open an issue to tighten them in P7.

## 8. ADRs in this phase

| ADR     | Decision                                                                                        | Key content                                                                                                            |
| ------- | ----------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------- |
| ADR-003 | Data residency: all resources in `ca-central-1`, inference only in `ca-central-1` / `ca-west-1` | IAM region deny, provider region pinning, residency check (implemented in P3)                                          |
| ADR-005 | No internet egress: no NAT/IGW, VPC endpoints only for PHI Lambdas                              | Endpoint availability results (§6), cost trade-off, which Lambdas sit outside VPC                                      |
| ADR-008 | Audit storage: two-bucket split, Object Lock mode per environment, 7-year retention in `prod`   | Governance/1 day in `demo`, compliance/7 years in `prod`, the two-layer guard, the `demo` delete-deny exemption (§3.5) |

Format: a short template in `docs/adr/0000-template.md` (context, decision, alternatives, consequences, status). Number files `ADR-003-data-residency.md` etc. to match the backlog IDs in System Design §15.

## 9. Risks for this phase

| Risk                                                     | Response                                                                                  |
| -------------------------------------------------------- | ----------------------------------------------------------------------------------------- |
| An interface endpoint isn't available in `ca-central-1`  | Fallbacks in §6. +1–2 days                                                                |
| Destroy fails on the Object Lock bucket                  | Test destroy on Wednesday right after T7, not on Friday. Governance bypass or 1-day wait  |
| Least-privilege `gh-deploy` policy eats the week         | Time-box to half a day, then accept broader permissions with a P7 issue (§7.3)            |
| Firehose → Object Lock compatibility is unknown until P2 | Not a P0 blocker. The bucket design already supports the direct-write fallback            |
| Model access approval still pending at end of W1         | Raised on Day 0. Escalate before P1 starts                                                |
| Interface endpoint hourly cost while developing          | Destroy `demo` overnight via `destroy.yml`. Single-AZ endpoints variable while developing |

## 10. M0 verification checklist

- [ ] PR with a trivial change: all `ci.yml` jobs green, plan comment posted
- [ ] PR with `object_lock_mode = "COMPLIANCE"` in `demo`: plan fails (validation) and the CI check fails (E4)
- [ ] PR touching `config/prompts/` without an ADR link: `adr-link` fails
- [ ] Merge: `deploy.yml` applies `demo` through `gh-deploy`. No AWS secrets exist in repo settings (E2)
- [ ] A push from a non-`master` branch can't assume `gh-deploy` (expect an `AssumeRoleWithWebIdentity` error)
- [ ] Upload to the audit bucket, then try to delete the object version as a non-deploy principal: denied
- [ ] Upload to either bucket without TLS or without KMS: denied
- [ ] checkov report has no unexplained skips
- [ ] Budget visible with the email subscription confirmed
- [ ] `destroy.yml` removes everything. A follow-up `plan` shows only creates (E3)
- [ ] Re-apply from scratch succeeds
- [ ] ADR-003, ADR-005, ADR-008 merged (E5). Endpoint table in §6 filled in (E6)
- [ ] Development plan milestone M0 closed with links to the runs above

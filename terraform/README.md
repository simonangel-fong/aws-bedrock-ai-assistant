# Terraform

All infrastructure for the assistant. Region: **`ca-central-1`** (System Design §3).

## Layout

```
terraform/
├── bootstrap/      # one-time, applied locally by an admin: state bucket, kms-tfstate, GitHub OIDC provider, gh-deploy / gh-plan roles
├── modules/        # reusable modules, no provider or backend blocks
│   ├── network/        # VPC, private subnets, VPC endpoints (no NAT, no IGW)
│   ├── identity/       # Cognito user pool, groups              (P2)
│   ├── api/            # API Gateway REST, authorizer           (P2)
│   ├── lambda/         # Lambda functions and roles             (P2+)
│   ├── data/           # KMS keys, app bucket, DynamoDB tables
│   ├── bedrock/        # guardrails, knowledge base             (P3, P4)
│   ├── audit/          # audit bucket (Object Lock), Firehose   (P0, P2)
│   └── observability/  # budget, alarms, dashboards
└── envs/
    └── demo/       # environment root: backend, providers, variables, module calls
```

`prod` is a reference configuration that reuses the same modules. It isn't deployed in the MVP (System Design §12).

## Requirements

- Terraform version in [`/.terraform-version`](../.terraform-version) (tfenv / tfswitch pick it up). The S3 backend uses native locking (`use_lockfile`), which needs ≥ 1.10.
- AWS credentials. CI uses GitHub OIDC; locally, use an SSO or admin profile. Never long-lived keys in the repo or in GitHub secrets.

## Bootstrap (once per account)

Run before anything else. It creates the remote state bucket and the CI roles.

```sh
terraform -chdir=terraform/bootstrap init
terraform -chdir=terraform/bootstrap apply
# then migrate bootstrap state into the new bucket (see bootstrap/README.md, T2)
```

## Working on `demo`

CI deploys `demo` on merge to `master`. Local runs are for development and troubleshooting.

```sh
terraform -chdir=terraform/envs/demo init -backend-config=backend.config -reconfigure
terraform fmt -recursive terraform
terraform -chdir=terraform/envs/demo validate
terraform -chdir=terraform/envs/demo plan -out=tfplan
terraform -chdir=terraform/envs/demo apply tfplan
```

`backend.config` is git-ignored and holds the state bucket name and key.

## Tear down

Interface VPC endpoints are billed hourly. Destroy `demo` when it's idle, preferably through the `destroy.yml` workflow:

```sh
terraform -chdir=terraform/envs/demo destroy
```

The audit bucket uses governance-mode Object Lock with 1-day retention in `demo`. Destroy needs a principal allowed `s3:BypassGovernanceRetention`, or a wait until retention expires.

## Rules

- **Compliance-mode Object Lock only in `prod`.** It's blocked by variable validation and a CI check (P0 plan §3.4).
- **Region pinning.** Providers are pinned to `ca-central-1`. Bedrock inference only in `ca-central-1` / `ca-west-1` (ADR-003).
- **No manual console changes.** Everything goes through a PR and CI (Development Plan §7).
- `checkov` runs on every PR. Skips must be inline, with a reason.

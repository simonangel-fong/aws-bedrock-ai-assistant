# Showcase Deployment

|              |                 |
| ------------ | --------------- |
| Status       | v0.2            |
| Owner        | simonangel-fong |
| Last updated | 2026-12-19      |

---

## 1. Purpose

`showcase` is an always-on, low-cost deployment used to demonstrate the assistant. **Budget is the main constraint.** The showcase keeps the controls a viewer can see and experience, and drops infrastructure-level compliance controls that cost money but don't change the demo.

> The showcase is **not** a compliant deployment. It holds **synthetic data only**. The core design documents remain the reference for production.

**Targets**

| Target              | Value                                                 |
| ------------------- | ----------------------------------------------------- |
| Fixed cost (idle)   | **≈ $0–3 / month**                                    |
| Variable cost       | Bedrock tokens and guardrails, cents per conversation |
| Hard monthly budget | $20 (configurable)                                    |
| Routine operations  | Creating viewer accounts on request                   |

## 2. Design rules

1. **Same code, different Terraform variables.** Every difference is an infrastructure setting. There's no showcase-only application code to maintain.
2. **Nothing billed by the hour.** Every service either scales to zero or stays within AWS Always Free allowances when idle.
3. **Keep what the demo shows.** Role-based access, guardrails, audit search, anomaly alerts and cost reporting must work, because they're the point of the demo.

## 3. What is kept and what is dropped

### Kept (visible in the demo, near-zero cost)

| Control                                       | Why it stays                                            |
| --------------------------------------------- | ------------------------------------------------------- |
| Cognito sign-in with TOTP MFA, role groups    | Shows role-based access. MFA is free                    |
| Server-side role checks, single-patient tools | Core of the clinician scenario                          |
| Guardrails (both profiles)                    | Shows PHI masking and injection resistance. Pay per use |
| PHI access audit log and auditor search       | Core of the audit scenario. S3 + Athena cost cents      |
| Anomaly detection and alerts                  | Shows breach detection. DynamoDB counters + SNS email   |
| Cost tracking, dashboard, monthly PDF         | Core of the finance scenario                            |
| Canada-only inference routes                  | Free. Keeps the residency story intact                  |
| Release manifest and evaluation evidence      | Small JSON files in S3                                  |

### Dropped (cost or complexity, not visible in the demo)

| Control (core design)                          | Showcase setting                                         | Saving / reason                           |
| ---------------------------------------------- | -------------------------------------------------------- | ----------------------------------------- |
| VPC, private subnets, interface endpoints      | **Lambdas run outside a VPC**                            | ≈ $24–112/month (hourly endpoint charges) |
| Customer-managed KMS keys                      | AWS-owned/managed encryption (SSE-S3, DynamoDB default)  | $2/month plus per-request fees            |
| Two buckets with Object Lock                   | **One bucket with folders**, no Object Lock              | Simpler. No 7-year retention cost         |
| 7-year audit retention, Glacier archive        | Audit and evidence expire after **90 days**              | Storage stays near zero                   |
| Bedrock model invocation logging               | Off                                                      | Storage and duplicate PHI-like data       |
| CloudTrail trail with data events              | Off. Default 90-day CloudTrail event history only (free) | Data event charges                        |
| Cognito threat protection (Plus tier)          | Off (Essentials or Lite tier)                            | Per-user charges                          |
| Point-in-time recovery (DynamoDB)              | Off. The reset job re-seeds the data instead             | Backup storage charges                    |
| X-Ray tracing, custom metrics beyond free tier | Off. Built-in metrics and logs only                      | Per-metric and per-trace charges          |
| Multi-AZ resources                             | Not applicable (fully serverless)                        | –                                         |
| Custom domain                                  | CloudFront default domain                                | Route 53 and domain fees                  |

## 4. Architecture

```
Browser ──► CloudFront ──► S3 bucket: web/
   ├─► Cognito (MFA, groups)
   └─► API Gateway REST (Cognito authorizer)
          └─► Lambdas (arm64, outside VPC)
                 ├─► Bedrock: Converse + Guardrails + Knowledge Base (S3 Vectors), Canada-only routes
                 ├─► DynamoDB on demand: patients, chats, usage, counters
                 ├─► S3 bucket: audit/ evidence/ reports/ runbooks/ athena-results/
                 └─► Athena (audit search), SNS (alerts), Cost Explorer (monthly report)
```

**Single bucket layout**

| Folder            | Content                                  | Lifecycle |
| ----------------- | ---------------------------------------- | --------- |
| `web/`            | UI assets (CloudFront OAC, `web/*` only) | –         |
| `runbooks/`       | Knowledge base source                    | –         |
| `reports/`        | Monthly PDF reports                      | 90 days   |
| `audit/`          | PHI access and security events           | 90 days   |
| `evidence/`       | Release manifests, evaluation results    | 90 days   |
| `athena-results/` | Audit query output                       | 1 day     |

Access is scoped by folder in IAM policies, as in the core design.

## 5. Cost estimate

**Idle (monthly)**

| Item                                                                |                                       Monthly |
| ------------------------------------------------------------------- | --------------------------------------------: |
| Lambda, API Gateway, DynamoDB, CloudFront, Cognito                  | $0 (Always Free / per-request at demo volume) |
| S3 storage (a few hundred MB, 90-day expiry)                        |                                       < $0.10 |
| S3 Vectors (a few runbooks)                                         |                                       < $0.10 |
| CloudWatch (logs with 7-day retention, ≤ 10 alarms, ≤ 3 dashboards) |                                          $0–2 |
| AWS Budgets (≤ 2 budgets)                                           |                                            $0 |
| **Fixed total**                                                     |                                    **≈ $0–3** |

**Per demo conversation** (variable): model tokens plus guardrail text units, typically **cents**. The showcase uses the cheapest model that passed the evaluation gates, with a lower `max_tokens`.

Free-tier eligibility depends on the account. Check the account's free-tier status before relying on the $0 lines.

## 6. Demo access

| Account type     | Use                                                                               | Lifecycle                                     |
| ---------------- | --------------------------------------------------------------------------------- | --------------------------------------------- |
| Persona accounts | `demo-clinician`, `demo-devops`, `demo-finance`, `demo-auditor` for the presenter | Permanent. MFA on the presenter's device      |
| Viewer accounts  | Personal accounts for people trying the demo                                      | Created on request. **Disabled after 7 days** |

Accounts aren't shared, so the audit search shows real per-person activity.

## 7. Cost guardrails

| Control            | Behaviour                                                                                        |
| ------------------ | ------------------------------------------------------------------------------------------------ |
| Per-user daily cap | Token cap per role (lower than in production)                                                    |
| Global daily cap   | Organization-wide token cap. When reached, chat returns "Demo paused, resumes tomorrow"          |
| Budget action      | A monthly AWS Budget ($20 default). On breach, it turns on the global pause and emails the owner |

## 8. Scheduled jobs

| Job                | Schedule              | Action                                                                                |
| ------------------ | --------------------- | ------------------------------------------------------------------------------------- |
| Reset              | Monthly, or on demand | Re-seed synthetic patients. Clear chats, usage and anomaly counters. Unblock personas |
| Viewer expiry      | Daily                 | Disable viewer accounts older than 7 days                                             |
| Model health check | Weekly                | One minimal call per configured model. Alert on failure or retirement                 |

All three run as one scheduled Lambda (EventBridge Scheduler), with no additional infrastructure.

## 9. Terraform variables

| Variable                    | `showcase`  | Core design default         |
| --------------------------- | ----------- | --------------------------- |
| `enable_vpc`                | `false`     | `true`                      |
| `use_customer_managed_keys` | `false`     | `true`                      |
| `bucket_layout`             | `single`    | `split`                     |
| `object_lock_mode`          | `none`      | `GOVERNANCE` / `COMPLIANCE` |
| `audit_retention_days`      | `90`        | `2557` (7 years)            |
| `invocation_logging`        | `false`     | `true`                      |
| `cloudtrail_data_events`    | `false`     | `true`                      |
| `dynamodb_pitr`             | `false`     | `true`                      |
| `xray_tracing`              | `false`     | `true`                      |
| `log_retention_days`        | `7`         | `90`                        |
| `vector_store`              | `s3vectors` | per ADR-006                 |
| `demo_accounts`             | `true`      | `false`                     |
| `global_daily_token_cap`    | set         | unset                       |
| `monthly_budget_usd`        | `20`        | per environment             |

The decision to run a reduced-compliance showcase is recorded in **ADR-012**.

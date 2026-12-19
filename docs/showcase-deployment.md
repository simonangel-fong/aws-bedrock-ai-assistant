# Showcase Deployment

|              |                                              |
| ------------ | -------------------------------------------- |
| Status       | v0.1                                         |
| Owner        | simonangel-fong                              |
| Last updated | 2026-12-18                                   |
| Related      | [System Design](system-design.md), [Development Plan](development-plan.md) |

---

## 1. Purpose

`showcase` is an always-on deployment of the MVP, used to demonstrate the assistant. It uses the same Terraform modules and the same compliance controls as the reference production design. Only cost and availability settings differ. It holds **synthetic data only**.

**Targets:** fixed cost of about **$30–40/month** plus Bedrock usage, and no routine operations work beyond adding demo users.

## 2. Profile differences

| Setting             | `showcase`                                         | `prod` (reference)          |
| ------------------- | -------------------------------------------------- | --------------------------- |
| VPC interface endpoints | Bedrock runtime, Bedrock agent runtime, Athena. **Single AZ** | Full set, 2 AZs |
| Audit writes        | Direct S3 PutObject (S3 gateway endpoint)          | Direct S3 or Firehose       |
| Anomaly alerts      | Audit event → Lambda outside the VPC → SNS         | Same                        |
| Vector store        | S3 Vectors                                         | Decided by ADR-006          |
| Object Lock         | Governance mode, 1 day                             | Compliance mode, 7 years    |
| Accounts            | Persona and expiring viewer accounts               | Admin-managed staff         |

Everything else is identical: Canada-only inference, no internet egress, MFA, guardrails, audit logging, encryption. Recorded in **ADR-012 (showcase vs production profile)**.

## 3. Cost estimate (idle)

| Item                                          | Monthly |
| --------------------------------------------- | ------: |
| 3 interface endpoints × 1 AZ ($0.011/h each)  |   ≈ $24 |
| 2 KMS keys                                    |     $2  |
| CloudWatch alarms and dashboard               |  ≈ $3–5 |
| Serverless services at idle (Lambda, API Gateway, DynamoDB, S3, CloudFront, Cognito, Athena) | ≈ $0–5 |
| **Fixed total**                               | **≈ $30–40** |
| Bedrock tokens                                | Cents per demo conversation, capped (§5) |

Endpoint price from the AWS Price List API, `ca-central-1`, 2026-12-18.

## 4. Demo access

| Account type      | Use                                         | Lifecycle                                                |
| ----------------- | ------------------------------------------- | -------------------------------------------------------- |
| Persona accounts  | `demo-clinician`, `demo-devops`, `demo-finance`, `demo-auditor`, used by the presenter | Permanent. MFA on the presenter's device |
| Viewer accounts   | Personal accounts for people trying the demo themselves | Created by the admin on request. **Disabled automatically after 7 days** by a scheduled Lambda |

Accounts are never shared between people, so the audit trail stays accurate, which is part of what the demo shows.

## 5. Cost guardrails

| Control              | Behaviour                                                                                     |
| -------------------- | --------------------------------------------------------------------------------------------- |
| Per-user daily cap   | Existing token cap per role (PRD FR-8)                                                        |
| Global kill switch   | An organization-wide daily token cap. When reached, chat returns "Demo paused, resumes tomorrow" |
| Budget action        | An AWS Budget at the monthly limit. On breach, it sets the kill switch and notifies the owner |

## 6. Operations

| Job                  | Schedule          | Action                                                                          |
| -------------------- | ----------------- | ------------------------------------------------------------------------------- |
| Reset                | Monthly, or on demand | Re-seed synthetic patients. Clear chat history, usage counters and anomaly counters. Unblock persona accounts. Audit records are kept |
| Model health check   | Weekly            | One minimal call to each configured model. Alert if a model fails or is retired |
| Viewer expiry        | Daily             | Disable viewer accounts older than 7 days                                       |

## 7. Development plan impact

| Phase | Addition                                                                                     |
| ----- | -------------------------------------------------------------------------------------------- |
| P0    | `terraform/envs/showcase` with the settings in §2. ADR-012                                   |
| P4    | S3 Vectors for the showcase knowledge base                                                   |
| P7    | Persona accounts, kill switch, budget action, reset job, model health check, viewer expiry. Deploy `showcase` |

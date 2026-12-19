# Development Plan: Internal AI Assistant (MVP)

|              |                                                                                                                        |
| ------------ | ---------------------------------------------------------------------------------------------------------------------- |
| Status       | v0.1                                                                                                                   |
| Owner        | simonangel-fong                                                                                                        |
| Last updated | 2026-12-18                                                                                                             |
| Inputs       | [PRD](prd.md), [System Design](system-design.md), [Threat Model](threat-model.md), [PIA](privacy-impact-assessment.md) |

---

## 1. Approach

- **Risk first.** The two biggest unknowns, model quality on Canada-only routes and latency under the synchronous API timeout, are settled by the model evaluation in Phase 1, before most of the features are built.
- **Compliance controls before features.** The audit pipeline, encryption and residency enforcement exist before any code touches patient data.
- **Vertical slices.** Each phase ends with something deployable and demonstrable in the `demo` environment.
- **Decisions recorded as they're made.** Each deferred decision becomes an ADR in the phase where it's resolved.

**Team and estimates:** one developer. Estimates are in full-time-equivalent weeks and include tests and documentation. Total: about **10 weeks**.

## 2. Phases and timeline

| Week →                                 | 1   | 2   | 3   | 4   | 5   | 6   | 7   | 8   | 9   | 10  |
| -------------------------------------- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P0 Foundation                          | ■   |     |     |     |     |     |     |     |     |     |
| P1 Synthetic data and model evaluation |     | ■   | ▣   |     |     |     |     |     |     |     |
| P2 Identity, API and audit core        |     |     | ▣   | ■   |     |     |     |     |     |     |
| P3 Clinical assistant                  |     |     |     |     | ■   | ▣   |     |     |     |     |
| P4 DevOps assistant                    |     |     |     |     |     | ▣   | ■   |     |     |     |
| P5 Finance and audit features          |     |     |     |     |     |     |     | ■   |     |     |
| P6 Web UI                              |     |     |     |     |     | ▣   | ▣   | ▣   | ■   |     |
| P7 Hardening and release               |     |     |     |     |     |     |     |     |     | ■   |

■ main focus, ▣ overlapping or part-time

### Milestones

| ID  | Milestone                                           | Target | Exit evidence                                                                            |
| --- | --------------------------------------------------- | :----: | ---------------------------------------------------------------------------------------- |
| M0  | Foundation deployed by CI, and fully destroyable    |   W1   | Green pipeline. `terraform destroy` succeeds                                             |
| M1  | Models selected with evidence                       |   W3   | ADR-001 (committed before results), ADR-002, scorecard in the evidence folder            |
| M2  | Sign-in, API and audit pipeline live                |   W4   | Role tests pass. Audit records land in the audit bucket under Object Lock                |
| M3  | Clinician scenario works end to end through the API |   W6   | AC-C1 to AC-C7 pass                                                                      |
| M4  | DevOps scenario works end to end through the API    |   W7   | AC-D1 to AC-D3 pass                                                                      |
| M5  | Finance and audit scenarios work through the API    |   W8   | AC-F1 to AC-F5, AC-A1 to AC-A5 pass                                                      |
| M6  | Web UI complete for all roles                       |   W9   | UI security tests (T-24, T-02, T-10) pass                                                |
| M7  | **MVP release** `v1.0.0`                            |  W10   | All acceptance criteria and security tests pass. Release manifest written. Demo recorded |

## 3. Work breakdown

### P0 Foundation (W1)

| Task                                                                                                              | Output                    |
| ----------------------------------------------------------------------------------------------------------------- | ------------------------- |
| Restructure the repo to the layout in System Design §11. Update `terraform/README`                                | Repo skeleton             |
| Terraform remote state (encrypted S3 backend), `terraform/envs/demo`, module stubs                                | Working `init/plan/apply` |
| GitHub OIDC deploy role, limited to `master`. Branch protection                                                   | Keyless CI                |
| CI workflow: `fmt`, `validate`, `plan`, lint, unit tests, checkov, ADR-link check                                 | `ci.yml`                  |
| KMS keys (`kms-phi`, `kms-internal`). Two S3 buckets with folder policies. Audit bucket in governance mode, 1 day | Storage foundation        |
| CI guard: compliance-mode Object Lock blocked outside `prod`                                                      | Safety check              |
| VPC with private subnets and VPC endpoints. No NAT                                                                | Network                   |
| AWS Budget with a low development threshold                                                                       | Cost guard                |
| ADR-003 (residency), ADR-005 (no egress), ADR-008 (audit storage)                                                 | ADRs                      |

**Verify early:** VPC endpoint availability in `ca-central-1` for each service (System Design §14).

### P1 Synthetic data and model evaluation (W2–W3)

| Task                                                                                                 | Output                           |
| ---------------------------------------------------------------------------------------------------- | -------------------------------- |
| Generate 100 Synthea patients, convert to the DynamoDB schema, add hand-made demo patients           | `data/` seed scripts and dataset |
| Write 10–15 sample runbooks (also used as KB content in P4)                                          | `kb/runbooks/`                   |
| Define tool schemas (shared with P3)                                                                 | `app/tools/schemas`              |
| **Write and commit ADR-001 (selection criteria) before any run**                                     | ADR-001                          |
| Build test sets: DevOps (~25), Clinical (~25), Safety (~15)                                          | `eval/datasets/`                 |
| Harness: Converse runner, tool simulation from the synthetic data, code checks, LLM judge, scorecard | `eval/`                          |
| Enable model access. Smoke test every candidate                                                      | Smoke-test log                   |
| Run the eligible and reference evaluations (3 runs per prompt). Human spot check (~10%)              | Results and scorecard            |
| Decide models per profile. Check p95 latency against the 28-s budget                                 | ADR-002                          |

**Decision point:** if no eligible model meets p95 ≤ 20 s with tool use, bring streaming (v1.1) into the MVP and re-plan P3.

### P2 Identity, API and audit core (W3–W4)

| Task                                                                                                                             | Output                  |
| -------------------------------------------------------------------------------------------------------------------------------- | ----------------------- |
| Cognito user pool: TOTP MFA, groups, admin-only sign-up, token lifetimes                                                         | Identity                |
| API Gateway REST with Cognito authorizer, request validation, throttling, access logs                                            | API                     |
| Shared Lambda library: auth context, group checks, structured logging, error model                                               | `app/shared/`           |
| Audit pipeline: Firehose → audit bucket. **Verify Object Lock delivery**, or use the direct-write fallback                       | Audit stream            |
| Session API (CRUD, ownership checks)                                                                                             | Sessions                |
| Admin API: create users, assign groups, unblock. `group_changed` events. Self-assignment refused. CloudTrail → EventBridge alert | Admin and T-04 controls |
| Draft OpenAPI spec                                                                                                               | `docs/api/openapi.yaml` |

### P3 Clinical assistant (W5–W6)

| Task                                                                                               | Output                          |
| -------------------------------------------------------------------------------------------------- | ------------------------------- |
| Patient tables and seeding in `demo`                                                               | Patient data                    |
| Profile loader and `clinical.yaml`. Residency check added to the deploy pipeline                   | Profiles, CI residency gate     |
| Patient tools: schema validation, result caps, **audit before return (fail closed)**               | `app/tools/`                    |
| Chat Lambda: Converse tool loop (max 3 rounds), context budget, history, usage records, daily caps | `POST /chat`                    |
| Clinical guardrail (Terraform) and ADR-007. Check contextual grounding availability                | Guardrail                       |
| Anomaly detection: counters, thresholds from config, hard limit, SNS alerts. ADR-010               | FR-10                           |
| Clinical prompt v1. Prompt and guardrail spec document                                             | `config/prompts/clinical/v1.md` |
| Tests: AC-C1 to AC-C7, T-06, T-14, T-21                                                            | Passing suite                   |

**Verify:** API Gateway integration timeout options (System Design §14).

### P4 DevOps assistant (W6–W7)

| Task                                                                                | Output               |
| ----------------------------------------------------------------------------------- | -------------------- |
| Knowledge base: embedding model, vector store, chunking, optional reranker. ADR-006 | KB                   |
| CI: runbook PHI scan, S3 sync to `runbooks/`, ingestion job                         | Automated KB updates |
| Non-clinical guardrail with PHI masking                                             | Guardrail            |
| DevOps profile and prompt: retrieval, citations, "not from runbooks" label          | DevOps chat          |
| Tests: AC-D1 to AC-D3, T-23, T-27                                                   | Passing suite        |

### P5 Finance and audit features (W8)

| Task                                                                                                                 | Output              |
| -------------------------------------------------------------------------------------------------------------------- | ------------------- |
| Usage aggregator (DynamoDB Streams → `usage_agg`). Pricing config                                                    | Real-time cost data |
| Finance API: summary, report list with presigned links                                                               | Finance endpoints   |
| Monthly report Lambda: Cost Explorer + aggregates → PDF → `reports/` + evidence copy with hash. EventBridge schedule | Monthly report      |
| Budget alerts at 50/80/100%                                                                                          | Alerts              |
| Audit API: Glue table, parameterized Athena queries, CSV export, auditor-query logging                               | Audit search        |
| Release manifest step in the deploy pipeline. Releases and evaluations API                                           | Evidence browsing   |
| Tests: AC-F1 to AC-F5, AC-A1 to AC-A5, T-09, T-12                                                                    | Passing suite       |

### P6 Web UI (W6–W9, alongside P3–P5)

| Task                                                                              | Output        |
| --------------------------------------------------------------------------------- | ------------- |
| SPA skeleton, Cognito sign-in with MFA, tokens kept in memory                     | Sign-in       |
| CloudFront with OAC on `web/`, response headers policy (CSP, HSTS, etc.). ADR-011 | Hosting       |
| Chat view (DevOps, clinical) with safe rendering and sanitization                 | Chat UI       |
| Finance dashboard and report downloads                                            | Finance UI    |
| Audit search, export, release and evaluation viewer                               | Audit UI      |
| Admin user management                                                             | Admin UI      |
| Tests: T-24 rendering, T-02 storage, T-10 caching, role-based navigation          | Passing suite |

### P7 Hardening and release (W10)

| Task                                                                                                        | Output                      |
| ----------------------------------------------------------------------------------------------------------- | --------------------------- |
| Run the full security test list from Threat Model §8                                                        | Test report                 |
| Observability: operations dashboard, alarms, X-Ray                                                          | FR-11                       |
| Log scan: no prompts, answers or PHI patterns in logs                                                       | T-08 evidence               |
| Operational runbooks (deploy, rollback, KB re-index, onboarding, anomaly response) and breach response plan | `docs/runbooks/`, PIA R3    |
| Compliance traceability matrix (PHIPA → requirement → control → test → evidence)                            | `docs/compliance-matrix.md` |
| README, demo script, recorded walkthrough of all four scenarios                                             | Release materials           |
| Tag `v1.0.0`. Release manifest. Tear down `demo` when not presenting                                        | MVP release                 |

## 4. Dependencies

```mermaid
flowchart LR
  P0[P0 Foundation] --> P1[P1 Data and evaluation]
  P0 --> P2[P2 Identity, API, audit]
  P1 -->|model IDs, tool schemas| P3[P3 Clinical]
  P2 -->|auth, audit pipeline| P3
  P1 -->|runbooks| P4[P4 DevOps]
  P2 --> P4
  P3 -->|usage records| P5[P5 Finance and audit]
  P2 --> P6[P6 Web UI]
  P3 & P4 & P5 --> P6
  P5 & P6 --> P7[P7 Hardening and release]
```

**Critical path:** P0 → P1 → P3 → P5 → P7. A delay in model evaluation delays everything after it.

## 5. Deferred decisions by phase

| Decision (PRD §11)                      | Phase | ADR     |
| --------------------------------------- | :---: | ------- |
| Object Lock mode per environment        |  P0   | ADR-008 |
| Model access per candidate, judge model |  P1   | ADR-001 |
| Model selection                         |  P1   | ADR-002 |
| API timeout and headroom                |  P3   | ADR-004 |
| Guardrail contextual grounding          |  P3   | ADR-007 |
| Vector store, embedding model, chunking |  P4   | ADR-006 |

## 6. Ways of working

| Area      | Practice                                                                                            |
| --------- | --------------------------------------------------------------------------------------------------- |
| Branching | Short-lived feature branches from `master`. PRs required. Squash merge                              |
| Commits   | Conventional commits (`feat:`, `fix:`, `docs:`, `infra:`)                                           |
| Releases  | Semantic version tags. Each deploy writes a release manifest                                        |
| ADRs      | Written when the decision is made, in the same PR as the change. AI configuration PRs must link one |
| Data      | Synthetic only. No real PHI in any environment, fixture or screenshot                               |
| Cost      | Destroy `demo` when idle (VPC endpoints bill hourly). Development budget alert from P0              |
| Tracking  | GitHub Issues per task, labelled by phase. One milestone per M0–M7                                  |

## 7. Definition of done

A task is done when:

1. Code and Terraform are merged through a PR with a passing pipeline (lint, tests, checkov, plan).
2. The related acceptance criteria and threat-model tests are automated and passing.
3. It's deployed to `demo` by CI, with no manual console changes.
4. No prompt text, answer text or PHI appears in logs (checked for chat-related work).
5. Docs are updated: ADR if a decision was made, OpenAPI for API changes, prompt spec for prompt changes.

## 8. Supporting documents produced during development

| Document                                            |           Phase           |
| --------------------------------------------------- | :-----------------------: |
| ADR-001 to ADR-011                                  |           P0–P6           |
| Model evaluation report (scorecard)                 |            P1             |
| OpenAPI specification                               |           P2–P5           |
| Prompt and guardrail specification                  |           P3–P4           |
| Test plan (ACs and security tests mapped to suites) | P2, maintained throughout |
| CI/CD and environment guide                         |     P0, updated in P5     |
| Operational runbooks, breach response plan          |            P7             |
| Compliance traceability matrix                      |            P7             |
| README and demo script                              |            P7             |

## 9. Schedule risks

| Risk                                                        | Effect          | Response                                                            |
| ----------------------------------------------------------- | --------------- | ------------------------------------------------------------------- |
| No eligible model meets the latency or quality gates        | Re-plan P3      | Bring streaming forward. Narrow tool use. Re-weigh with an ADR      |
| Firehose can't deliver to the Object Lock bucket            | +2–3 days in P2 | Direct S3 write fallback (already designed)                         |
| VPC endpoint missing in `ca-central-1` for a needed service | +1–2 days in P0 | Move the non-PHI function outside the VPC                           |
| Model access approval delays                                | P1 slips        | Request access on day 1 of P0                                       |
| UI work takes longer than planned                           | M6 slips        | API-first scenarios already demonstrable at M3–M5. Reduce UI polish |
| Scope creep from backlog items                              | MVP slips       | Backlog stays closed until `v1.0.0`                                 |

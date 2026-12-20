# Development Plan: Internal AI Assistant (MVP)

|              |                                                                                                                        |
| ------------ | ---------------------------------------------------------------------------------------------------------------------- |
| Status       | v0.4                                                                                                                   |
| Owner        | simonangel-fong                                                                                                        |
| Last updated | 2026-12-19                                                                                                             |
| Inputs       | [PRD](prd.md), [System Design](system-design.md), [Threat Model](threat-model.md), [PIA](privacy-impact-assessment.md) |

---

## 1. Approach

- **Deployable first.** P0 makes the project deployable. Nothing feature-specific.
- **Vertical slices.** Each phase delivers one scenario end to end, from sign-in to UI.
- **Built with its first consumer.** Infrastructure, tooling and folders are created when first used.
- **Evaluate in context.** Each assistant's model is chosen in its own phase, through the real pipeline.
- **Tests with each task.** A task is done only when its "Verified by" tests pass. P5 re-runs them as a regression.

DevOps comes before clinical: it builds the shared chat core without PHI. In P1 the chat Lambda runs outside the VPC (no PHI yet); P2 moves it inside before patient data is deployed.

One developer, phases in sequence. Estimates in working days, including tests and docs. Milestones are demonstrated in `demo`.

## 2. Timeline and milestones

| Phase                 | Goal                                                       |   Days   |  Weeks  | Milestone and exit evidence                                                                                      |
| --------------------- | ---------------------------------------------------------- | :------: | :-----: | ---------------------------------------------------------------------------------------------------------------- |
| P0 Deployability      | A merge to `master` deploys, no stored AWS keys            |    3     |   W1    | **M0.** PR shows a plan. Merge applies `dev` via OIDC. Destroy succeeds                                          |
| P1 DevOps assistant   | A user signs in and gets cited runbook answers in the UI   |    23    |  W1–W6  | **M1.** ADR-001 before any run, ADR-002 (DevOps). AC-D1–D3, T-02, T-03, T-07, T-10, T-11, T-16, T-23, T-24, T-27 |
| P2 Clinical assistant | A clinician gets an audited patient summary in the UI      |   17.5   |  W6–W9  | **M2.** ADR-002 (clinical), latency decision. AC-C1–C7, T-05, T-06, T-08, T-12, T-14, T-21, T-22                 |
| P3 Audit and admin    | An auditor searches access records; an admin manages users |    9     | W9–W11  | **M3.** AC-A1–A5, T-04, T-09. Release manifest on deploy                                                         |
| P4 Finance            | Finance sees costs and the monthly report                  |    7     | W11–W12 | **M4.** AC-F1–F5                                                                                                 |
| P5 Release            | `v1.0.0`                                                   |    6     | W12–W13 | **M5.** Full regression passes. Demo recorded                                                                    |
| Contingency           | ~15%                                                       |    10    | W14–W15 | Latest release date: W15                                                                                         |
| **Total**             |                                                            | **75.5** | **15**  |                                                                                                                  |

**Critical path:** all phases, in order. Highest risk: clinical latency with tool use (P2).

## 3. Work breakdown

### P0 Deployability (3 d)

| Task                                                                                                                                                                 | Days | Verified by                                             |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------------- | :--: | ------------------------------------------------------- |
| Repo tooling: `.gitignore`, `.gitattributes`, CODEOWNERS                                                                                                             | 0.5  | Files committed                                         |
| Terraform layout: `envs/global`, state in the central bucket                                                                                                         | 0.5  | `init`/`plan` per root                                  |
| Keyless CI/CD: CI roles (existing OIDC provider), `envs/dev`, pre-commit checks, one pipeline (`terraform.yml`), GitHub environments, branch protection, CI/CD guide | 1.5  | Merge applies `dev`. Other branches can't deploy (T-17) |
| M0 verification: destroy and re-apply `dev`                                                                                                                          | 0.5  | M0 evidence                                             |

### P1 DevOps assistant (23 d)

| Task                                                                                                        | Days | Verified by               |
| ----------------------------------------------------------------------------------------------------------- | :--: | ------------------------- |
| Model access request (day 1). Cost guard, unless the account has one                                        | 0.5  | Access recorded           |
| **ADR-001: selection criteria, committed before any evaluation run**                                        | 0.5  | AC-A4                     |
| Python tooling. Shared library: auth, group checks, structured logging, errors, metrics, X-Ray              | 1.5  | T-03, T-07                |
| Cognito: TOTP MFA, groups, admin-only sign-up. Users created by script                                      |  1   | T-02                      |
| API Gateway: authorizer, validation, throttling, access logs, `no-store`. Timeout check, ADR-004            |  1   | T-10                      |
| Chat core: profile loader, Converse, history. ADR-009                                                       |  2   | Unit tests                |
| Usage records, daily caps, chat dashboard and alarms                                                        |  1   | T-16                      |
| Session API with ownership checks                                                                           |  1   | Cross-user access refused |
| Sample runbooks (10–15). DevOps, safety and retrieval test sets                                             |  2   | PR review (T-28)          |
| Knowledge base, chosen with the retrieval evaluation. CI: PHI scan, sync, ingestion. ADR-006                | 2.5  | T-27                      |
| Non-clinical guardrail with PHI masking. ADR-007                                                            |  1   | AC-D3, T-23               |
| Residency check in the deploy pipeline. ADR-003                                                             |  1   | T-11                      |
| Evaluation harness: real-pipeline runner, code checks, LLM judge, scorecard                                 |  2   | Unit tests                |
| DevOps evaluation, model choice, p95 latency check                                                          | 1.5  | ADR-002, scorecard        |
| DevOps profile and prompt: citations, "not from runbooks" label                                             |  1   | AC-D1, AC-D2              |
| Chat UI: sign-in with MFA, tokens in memory, safe rendering. CloudFront with OAC, security headers. ADR-011 |  3   | T-02, T-24                |
| `demo` environment: root, GitHub environment, deploy role trust. First milestone deploy                     | 0.5  | M1 shown in `demo`        |

**Decision point:** p95 > 20 s → bring streaming (v1.1) into P1.

### P2 Clinical assistant (17.5 d)

| Task                                                                                          | Days | Verified by               |
| --------------------------------------------------------------------------------------------- | :--: | ------------------------- |
| VPC endpoint availability check                                                               | 0.5  | Recorded in ADR-005       |
| Synthea and hand-made patients. Clinical test set with adversarial prompts                    |  2   | No real PHI               |
| `kms-phi`, VPC, endpoints, no NAT. Chat Lambda into the VPC. ADR-005                          | 1.5  | No internet route         |
| Audit bucket, Object Lock (governance in `dev`/`demo`), compliance-mode guard. ADR-008        |  1   | T-12                      |
| Audit pipeline: Firehose → audit bucket, or direct-write fallback                             | 1.5  | Records under Object Lock |
| Patient tables and seeding                                                                    | 1.5  | Seed loads                |
| Patient tools: validation, caps, audit before return (fail closed). Tool loop, context budget |  3   | AC-C1–C4, T-14            |
| Anomaly detection: counters, thresholds, hard limit, alerts. ADR-010                          | 1.5  | AC-C7, T-05, T-06         |
| Clinical guardrail, grounding check. ADR-007                                                  |  1   | AC-C6, T-21, T-22         |
| Clinical prompt with disclaimer. Prompt and guardrail spec                                    |  1   | AC-C5                     |
| Clinical evaluation with tools, model choice, p95 latency check                               | 1.5  | ADR-002, scorecard        |
| Log scan in CI                                                                                | 0.5  | T-08                      |
| Clinical chat view                                                                            |  1   | Role-based navigation     |

**Decision point:** p95 > 20 s with tools → bring streaming into P2. P3 and P4 don't depend on it.

### P3 Audit and admin (9 d)

| Task                                                                          | Days | Verified by        |
| ----------------------------------------------------------------------------- | :--: | ------------------ |
| Audit API: Athena search, CSV export, auditor-query logging                   | 2.5  | AC-A1, AC-A5, T-09 |
| Admin API: users, groups, unblock. Self-assignment refused. CloudTrail alerts |  2   | T-04               |
| Release manifest in the deploy pipeline. Releases and evaluations API         | 1.5  | AC-A2, AC-A3       |
| Audit UI: search, export, evidence viewer                                     |  2   | Read-only          |
| Admin UI                                                                      |  1   | Admin-only         |

### P4 Finance (7 d)

| Task                                                                 | Days | Verified by  |
| -------------------------------------------------------------------- | :--: | ------------ |
| Usage aggregator, pricing table                                      | 1.5  | AC-F1        |
| Finance API                                                          |  1   | AC-F5        |
| Monthly report: Cost Explorer + aggregates → PDF, archived with hash | 2.5  | AC-F2, AC-F3 |
| Budget alerts at 50/80/100%                                          | 0.5  | AC-F4        |
| Finance dashboard                                                    | 1.5  | AC-F1, AC-F5 |

### P5 Release (6 d)

| Task                                               | Days | Verified by       |
| -------------------------------------------------- | :--: | ----------------- |
| Full regression: all ACs and Threat Model §8 tests | 1.5  | Test report       |
| Operational runbooks, breach response plan         | 1.5  | PIA R3            |
| Compliance traceability matrix                     | 1.5  | Matrix complete   |
| README, demo script, recorded walkthrough          |  1   | Release materials |
| Tag `v1.0.0`, release manifest                     | 0.5  | MVP release       |

## 4. Ways of working

| Area         | Practice                                                                             |
| ------------ | ------------------------------------------------------------------------------------ |
| Branching    | Feature branches from `master`, PRs, squash merge, conventional commits              |
| ADRs         | Written in the PR that makes the decision. AI configuration PRs must link one        |
| Data         | Synthetic only. No real PHI anywhere                                                 |
| Environments | `global` (CI roles, admin-applied), `dev` (CI on merge), `demo` (manual, milestones) |
| Cost         | Destroy `dev`/`demo` when idle from P2 (VPC endpoints bill hourly)                   |
| Tracking     | One GitHub issue per task, one milestone per M0–M5. Re-estimate at each milestone    |

## 5. Definition of done

1. Merged through a PR with a passing pipeline (lint, tests, checkov, plan).
2. Its "Verified by" tests are automated and passing.
3. Deployed to `dev` by CI. No console changes.
4. No prompt text, answer text or PHI in logs.
5. Docs updated: ADR, OpenAPI or prompt spec, as applicable.

## 6. Risks

| Risk                                    | Response                                                  |
| --------------------------------------- | --------------------------------------------------------- |
| No model meets latency or quality gates | Bring streaming forward. Narrow tool use. ADR             |
| Model access delays                     | Request on P1 day 1. Build identity, API and UI meanwhile |
| P1 overruns (it builds the shared core) | Use contingency. Minimal P1 UI                            |
| Firehose can't write to Object Lock     | Direct S3 write fallback                                  |
| VPC endpoint missing in `ca-central-1`  | Move the non-PHI function outside the VPC                 |
| Contingency used up before P5           | Move the monthly PDF report to v1.1                       |
| Scope creep                             | Backlog closed until `v1.0.0`                             |

## 7. Change log

| Version | Date       | Change                                                 |
| ------- | ---------- | ------------------------------------------------------ |
| v0.1    | 2026-12-18 | First plan (horizontal layers, 10 weeks)               |
| v0.2    | 2026-12-19 | Vertical slices. P0 limited to deployability           |
| v0.3    | 2026-12-19 | Task estimates, contingency (15 weeks), tests per task |
| v0.4    | 2026-12-19 | Condensed                                              |

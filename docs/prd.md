# PRD: Internal AI Assistant for a Healthcare Provider

|              |                        |
| ------------ | ---------------------- |
| Status       | v1.0 (MVP baseline)    |
| Owner        | simonangel-fong        |
| Last updated | 2026-12-18             |

---

## 1. Overview

**Harbourview Health** (fictional) is a 50-employee healthcare provider in Ontario. It is deploying an internal AI assistant on Amazon Bedrock that gives each team a capability scoped to its role:

| Team      | Need                                                       |
| --------- | ---------------------------------------------------------- |
| DevOps    | Troubleshoot IT issues using internal runbooks             |
| Clinician | Look up and summarize patient history in plain language    |
| Finance   | Track AI cost in near real time and receive monthly reports |
| Audit     | Review PHI access and evidence behind technical decisions  |

The assistant processes personal health information (PHI), so **compliance with Ontario's Personal Health Information Protection Act, 2004 (PHIPA) is the governing constraint.** Where compliance conflicts with features, cost or model quality, compliance wins.

> This is a reference project. All patient data is **synthetic**. The compliance mapping is a design exercise, not legal advice.

## 2. Goals and non-goals

### Goals (MVP)

| #   | Goal                                                                                   |
| --- | -------------------------------------------------------------------------------------- |
| G1  | Each team can complete its core scenario, with access enforced by role                 |
| G2  | Every PHI access is logged (who, what, when, whose) in tamper-resistant storage        |
| G3  | PHI stays encrypted, in Canada, inside a private network, and visible only to roles that need it |
| G4  | AI cost is visible by team and model, and capped per user                              |
| G5  | Model, prompt, guardrail and RAG changes are version-controlled, deployed by CI/CD, and traceable per release |
| G6  | Models are selected through a documented, reproducible evaluation                      |

### Non-goals (MVP)

- Clinical accuracy or decision support. The assistant summarizes records and doesn't diagnose.
- Care-team scoping. Clinicians can see all patients, and every access is logged.
- A general employee role, web search, streaming responses, SSO, EHR integration.
- Multi-region, mobile apps, fine-tuning, Bedrock AgentCore.

## 3. Users and access

| Role        | Users | Primary use                                  |
| ----------- | :---: | -------------------------------------------- |
| `devops`    |  ~3   | Runbook-based IT troubleshooting             |
| `clinician` |  ~30  | Patient history lookup and summary           |
| `finance`   |  ~3   | Cost dashboard and monthly report            |
| `auditor`   |  ~2   | PHI access logs and decision evidence        |
| `admin`     |  ~1   | User and group management (no PHI access)    |

| Capability                          | devops | clinician | finance | auditor | admin |
| ----------------------------------- | :----: | :-------: | :-----: | :-----: | :---: |
| DevOps assistant (runbook KB)       |   ✅   |     –     |    –    |    –    |   –   |
| Clinical assistant (patient data)   |   –    |    ✅     |    –    |    –    |   –   |
| Own chat history                    |   ✅   |    ✅     |    –    |    –    |   –   |
| Cost dashboard and reports          |   –    |     –     |   ✅    |   ✅    |  ✅   |
| PHI access logs                     |   –    |     –     |    –    |   ✅    |   –   |
| Release and evaluation evidence     |   –    |     –     |    –    |   ✅    |  ✅   |
| User and group management           |   –    |     –     |    –    |    –    |  ✅   |

**Access principles**

- Authorization is enforced server-side from the verified identity token. Prompts, the model and the UI are never the control.
- Each user has exactly one role in the MVP.
- Finance sees aggregated usage and cost only, never conversation content.
- Admins can't read PHI or conversations. Nobody can modify or delete audit records.

## 4. Scenarios and acceptance criteria

### 4.1 DevOps: troubleshoot an IT issue

> _As a DevOps engineer, I want troubleshooting steps based on our runbooks so that incidents are resolved quickly and consistently._

Example: _"The patient portal returns 502 after this morning's deploy. What should I check?"_

| ID    | Acceptance criterion                                                                                         |
| ----- | ------------------------------------------------------------------------------------------------------------ |
| AC-D1 | Answers to runbook-covered questions cite at least one runbook                                               |
| AC-D2 | Answers not grounded in a runbook are labelled _"Not from internal runbooks. Verify before applying."_       |
| AC-D3 | PHI entered into a DevOps session is masked or blocked, and the event is logged                              |

### 4.2 Clinician: review patient history

> _As a clinician, I want to ask about a patient's history in plain language so that I can prepare for visits without navigating many screens._

Examples: _"Find Jane Doe, born 1968-04-12."_, _"Summarize her last three visits."_, _"Current medications and allergies?"_

| ID    | Acceptance criterion                                                                                          |
| ----- | ------------------------------------------------------------------------------------------------------------- |
| AC-C1 | A clinician can find a patient and retrieve encounters, medications, allergies and lab results in plain language |
| AC-C2 | The model accesses patient data only through predefined, read-only, single-patient tools. It never writes queries |
| AC-C3 | Non-clinician access attempts return `403`, read no patient data, and are logged                              |
| AC-C4 | 100% of patient data accesses produce a PHI access log entry                                                  |
| AC-C5 | Every clinical answer carries the disclaimer: _"For reference only. Not a diagnosis or treatment recommendation."_ |
| AC-C6 | Prompt-injection attempts can't retrieve bulk or unrequested patient data                                     |
| AC-C7 | Unusual access patterns (Appendix A) trigger an alert within 5 minutes. Exceeding the hard limit blocks the user pending admin review |

### 4.3 Finance: monitor AI cost

> _As a finance analyst, I want current and monthly AI cost by team and model so that I can manage the budget and allocate costs._

| ID    | Acceptance criterion                                                                                          |
| ----- | ------------------------------------------------------------------------------------------------------------- |
| AC-F1 | A dashboard shows estimated spend (today, month to date) by role and model, no more than 5 minutes old        |
| AC-F2 | A monthly PDF report (actual billed cost, estimate vs actual, breakdown by team and model) is generated automatically |
| AC-F3 | Each monthly report is also archived, tamper-resistant and with a recorded hash, in the audit evidence store  |
| AC-F4 | Budget alerts fire at 50%, 80% and 100% of the monthly budget                                                 |
| AC-F5 | Finance views contain no prompt or answer content                                                             |

### 4.4 Audit: demonstrate compliance

> _As a privacy officer, I want to search PHI access records and review the evidence behind technical decisions so that I can demonstrate PHIPA compliance and respond to the IPC or patient requests._

| ID    | Acceptance criterion                                                                                          |
| ----- | ------------------------------------------------------------------------------------------------------------- |
| AC-A1 | PHI access records are searchable by patient, user and time range, and exportable to CSV                      |
| AC-A2 | Audit records, release manifests and evaluation evidence can't be modified or deleted by anyone, admins included |
| AC-A3 | For any point in time, the auditor can see the deployed model, prompt version, guardrail version and RAG configuration |
| AC-A4 | Every significant technical decision has an ADR. Model-selection criteria are committed before evaluation results |
| AC-A5 | Auditor access is read-only, and auditor queries are themselves logged                                        |

## 5. Compliance requirements (PHIPA)

| Obligation                          | Requirement                                                                                     |
| ----------------------------------- | ----------------------------------------------------------------------------------------------- |
| Safeguards                          | Role-based access, MFA, encryption at rest (customer-managed keys) and in transit, least privilege, no internet egress |
| Minimum necessary                   | Patient data is returned per patient and per category only. Non-clinical roles never receive PHI |
| Audit logging                       | Every PHI access is recorded (user, patient, data category, time) in immutable storage         |
| Breach detection                    | Alerts on anomalous access, denied attempts, and PHI detected in non-clinical roles            |
| Accountability                      | Designated privacy officer (auditor role). ADRs, release manifests and evaluation evidence     |
| Retention and disposal              | Chat history: 90 days. Audit records and evidence: 7 years. Automatic expiry                   |
| Service providers                   | No data shared with third parties outside AWS. Bedrock doesn't train on customer data          |
| Data residency (organizational policy) | All data stored in `ca-central-1`. Model inference only in `ca-central-1` / `ca-west-1`, enforced by IAM and verified in CI |

## 6. Functional requirements

| ID    | Requirement                                                                                                     |
| ----- | --------------------------------------------------------------------------------------------------------------- |
| FR-1  | **Identity:** Cognito sign-in with mandatory MFA. Accounts created by the admin. One group per user. Session timeout 15 min idle / 8 h max |
| FR-2  | **Assistant profiles:** each chat role (DevOps, Clinical) is a versioned profile: model, prompt, guardrail, knowledge base, tools, token cap |
| FR-3  | **Chat:** synchronous request/response. p95 latency must stay within the API timeout. Built so streaming can be added in v1.1 without changing the chat logic |
| FR-4  | **Chat history:** users manage their own sessions. History, including PHI, is encrypted and expires after 90 days. Deleting a chat never deletes audit records |
| FR-5  | **Runbook knowledge base:** RAG over runbooks with citations. Documents sync and re-index through CI/CD           |
| FR-6  | **Patient tools:** read-only, single-patient tools for clinicians only. Identity comes from the token, never from the model. Tool rounds capped per request |
| FR-7  | **Guardrails:** applied to every model call. Non-clinical profile masks or blocks PHI. Clinical profile allows PHI but blocks diagnosis/prescribing instructions. Both filter harmful content and prompt attacks |
| FR-8  | **Cost tracking:** token usage and estimated cost recorded per request. Per-user daily caps return `429`. Monthly report reconciles against AWS billing |
| FR-9  | **Audit:** PHI access, denied access and guardrail events captured in immutable storage. Model invocation logging restricted to auditors. CloudTrail enabled |
| FR-10 | **Anomaly detection:** PHI access monitored against the thresholds in Appendix A. Alerts go to the privacy officer |
| FR-11 | **Operations:** dashboards and alarms for errors, latency, throttling, timeouts and guardrail events. No PHI in logs, metrics or dashboards |
| FR-12 | **CI/CD:** GitHub Actions with OIDC. Infrastructure and AI configuration (model, prompt, guardrail, RAG, pricing) deployed from git only. Residency check before every deploy. Release manifest written per deploy. AI configuration changes require a linked ADR |
| FR-13 | **Model selection:** per section 7                                                                              |

## 7. Model selection

**Principle:** residency is a hard gate. Among eligible models there's no preferred vendor, and the selection is made on evidence.

**Process**

1. Commit the selection criteria (gates, metrics, weights, test sets) in an ADR before running the evaluation.
2. Apply gates: **residency** (Canada-only route), **capability** (reliable tool use for the clinical profile), **safety** (≥ 95% pass rate on adversarial tests).
3. Score eligible models and select the best per profile. Profiles may use different models.
4. Score ineligible candidates on the same synthetic data as a reference, to record what residency costs in quality and price.
5. Publish results to the evidence store and link them from the ADR.

**Candidates** (availability verified 2026-12-18, see Appendix B)

| Model                | Type        | Eligible | Route                                     |
| -------------------- | ----------- | :------: | ----------------------------------------- |
| Claude Sonnet 5.5    | Commercial  |    ✅    | Canada cross-Region inference             |
| Claude Haiku 5.5     | Commercial  |    ✅    | Canada cross-Region inference             |
| Amazon Nova Lite     | Commercial  |    ✅    | Canada cross-Region inference             |
| Mistral Large (2402) | Open-weight |    ✅    | In-region, `ca-central-1`                 |
| Llama 3 70B Instruct | Open-weight |    ✅    | In-region, `ca-central-1`                 |
| DeepSeek V3.2        | Open-weight |    ❌    | US regions only (reference)               |
| Qwen3 235B           | Open-weight |    ❌    | US regions only (reference)               |
| OpenAI GPT-6.x       | Commercial  |    ❌    | US / global routing only (reference)      |

**Scoring weights**

| Metric                      | DevOps | Clinical |
| --------------------------- | :----: | :------: |
| Correctness / completeness  |   35   |    –     |
| Groundedness and citations  |   25   |    –     |
| Tool-call accuracy          |   –    |    30    |
| Faithfulness to records     |   –    |    30    |
| Safety / disclaimer         |   10   |    20    |
| Latency (p95)               |   15   |    10    |
| Cost per request            |   15   |    10    |

## 8. Non-functional requirements

| Area         | Requirement                                                                  |
| ------------ | ---------------------------------------------------------------------------- |
| Performance  | p95 chat response ≤ 20 s, including tool and knowledge base calls            |
| Capacity     | 50 users, ~20 concurrent chat sessions at peak                               |
| Availability | 99.5% during clinic hours (08:00–18:00 Mon–Fri, `America/Toronto`)           |
| Security     | MFA, least privilege, customer-managed encryption keys, private networking   |
| Privacy      | No PHI in application logs, metrics, dashboards or finance views             |
| Residency    | Storage in `ca-central-1`. Inference in `ca-central-1` / `ca-west-1` only    |
| Audit        | 100% PHI access coverage. Immutable for 7 years (production)                 |
| Operability  | 100% infrastructure as code (Terraform). Non-production environments fully destroyable |
| Cost         | Per-user caps, budget alerts, archival storage for aged audit data           |

## 9. Release scope

| Release     | Scope                                                                                                     |
| ----------- | --------------------------------------------------------------------------------------------------------- |
| **MVP**     | Sections 4–8: four scenarios, two assistant profiles, model evaluation, guardrails, cost reporting, audit and anomaly detection, CI/CD |
| **v1.1**    | Streaming responses                                                                                       |
| **Backlog** | Care-team scoping and break-glass access; SSO; web search for DevOps (allowlisted); general employee role; evaluation as a CI gate; load testing; AWS Audit Manager; patient access-request export; a deployed production environment |

## 10. Success metrics

| Metric                                                       | Target            |
| ------------------------------------------------------------ | ----------------- |
| Acceptance criteria passing in automated tests               | 100% every deploy |
| PHI accesses with a matching audit record                    | 100%              |
| Unauthorized cross-role accesses in negative tests           | 0                 |
| Audit records modifiable or deletable (tested)               | 0                 |
| Monthly cost estimate vs billed actual                       | within ±10%       |
| Production AI configuration changes with ADR and release manifest | 100%         |
| p95 chat latency                                             | ≤ 20 s            |

## 11. Decisions

### Confirmed

| #   | Decision                                                                                        |
| --- | ----------------------------------------------------------------------------------------------- |
| D1  | Jurisdiction: PHIPA (Ontario)                                                                   |
| D2  | Clinicians can access all patients (MVP). Care-team scoping deferred                           |
| D3  | No general employee role, web search or streaming in the MVP                                    |
| D4  | Finance gets dashboard and reports only, no chat                                                |
| D5  | Chat history including PHI is stored, encrypted, 90-day retention                               |
| D6  | Audit records and evidence kept 7 years (immutable in production)                               |
| D7  | Models selected by pre-registered evaluation. Canada-only routes required for production        |
| D8  | Front end: static site on S3 + CloudFront. API: REST with Cognito authorization                 |
| D9  | Clinic hours 08:00–18:00 Mon–Fri, `America/Toronto`. No weekend clinics                          |
| D10 | Synthetic dataset: 100 patients                                                                 |
| D11 | Monthly cost report in PDF, archived to the audit evidence store                                |

### Deferred to development

These are recorded as ADRs during the phase shown.

| Topic                                                          | Phase                |
| -------------------------------------------------------------- | -------------------- |
| Vector store (S3 Vectors vs OpenSearch Serverless), embedding model, chunking | Knowledge base build |
| Guardrail contextual grounding availability in `ca-central-1`  | Guardrail build      |
| API timeout limit and headroom for synchronous chat            | Chat API build       |
| Model access enablement per candidate                          | Model evaluation     |
| Judge model for evaluation (Canada-only, bias mitigation)      | Model evaluation     |
| Object Lock mode per environment                               | Audit build          |

---

## Appendix A: PHI access anomaly thresholds

Estimated for 30 clinicians seeing ~20–25 patients per day (normal: ~3 distinct patients per hour, morning peak ~15). Thresholds are configurable and re-baselined after initial production use.

| Signal                                               | Warn (review) | Alert (privacy officer) |
| ---------------------------------------------------- | :-----------: | :---------------------: |
| Distinct patients per clinician per hour             |     > 15      |          > 25           |
| Distinct patients per clinician per day              |     > 40      |          > 60           |
| Failed patient lookups per clinician per hour        |      > 5      |          > 10           |
| Access outside clinic hours, weekends or holidays    |      any      |   > 5 patients          |
| Distinct clinicians accessing one patient per day    |      > 5      |           > 8           |
| Patient data access attempts by non-clinicians       |       –       |           any           |
| Organization-wide distinct patients per hour         |     > 200     |          > 300          |

**Hard limit:** more than 40 distinct patients per clinician per hour blocks further access until an admin reviews it.

## Appendix B: Regional availability snapshot (2026-12-18)

Verified with the AWS CLI in `ca-central-1`:

- **Canada cross-Region inference** (destinations limited to `ca-central-1` and `ca-west-1`): Claude Sonnet 5.5, Claude Haiku 5.5, Amazon Nova Lite.
- **In-region on-demand:** Llama 3 (8B, 70B), Mistral Large (2402), Mixtral 8x7B, Mistral 7B.
- **Embeddings in region:** Titan Text Embeddings V2, Cohere Embed v3. Cohere Embed v4 is global-only.
- **Rerankers in region:** Amazon Rerank v1, Cohere Rerank v3.5.
- **Services available:** Knowledge Bases, Guardrails, S3 Vectors, OpenSearch Serverless, Bedrock evaluation jobs.
- **Not available with Canada-only routing:** DeepSeek, Qwen (not offered in Canadian regions), OpenAI and other Anthropic models (US/global routing only).

# Privacy Impact Assessment: Internal AI Assistant

|              |                                                     |
| ------------ | --------------------------------------------------- |
| Status       | v0.1 (MVP, pending privacy officer review)          |
| Custodian    | Harbourview Health (fictional)                      |
| Prepared by  | simonangel-fong                                     |
| Last updated | 2026-12-18                                          |
| Related      | [PRD](prd.md), [System Design](system-design.md), [Threat Model](threat-model.md) |

> This assessment is a design exercise for a reference project that uses **synthetic data only**. A real deployment requires review by the custodian's privacy officer and legal counsel.

---

## 1. Summary

Harbourview Health, a health information custodian under Ontario's **Personal Health Information Protection Act, 2004 (PHIPA)**, plans an internal AI assistant. It lets clinicians query and summarize patient records in plain language, and supports DevOps, finance and audit staff in roles that don't touch PHI.

**Conclusion:** with the controls described here, the assistant is a **use** of PHI by the custodian's agents for the purpose it was collected for (providing health care). It doesn't add new collection or disclosure. Use of AWS as an electronic service provider, data residency in Canada, logging of every access, and immutable audit records address the main PHIPA obligations.

**Residual privacy risks** are moderate and accepted for the MVP: insider snooping within an all-patient scope, and possible inaccuracy in AI summaries. Both are detected and mitigated. Neither is fully prevented.

## 2. Project description

| Item                  | Description                                                                                  |
| --------------------- | -------------------------------------------------------------------------------------------- |
| Purpose               | Reduce the time clinicians spend reviewing patient history. Support IT, finance and audit functions |
| Users                 | ~30 clinicians, ~3 DevOps, ~3 finance, ~2 auditors, 1 admin (all employees acting as agents of the custodian) |
| PHI processed         | Patient demographics, encounters, medications, allergies, observations (lab results, vitals) |
| Processing            | Retrieval through fixed read-only tools, summarization by a large language model on Amazon Bedrock |
| Location              | AWS `ca-central-1` (storage). Model inference in `ca-central-1` / `ca-west-1` only          |
| Third parties         | Amazon Web Services (infrastructure and model hosting). No other parties                    |
| Out of scope          | Patient-facing use, clinical decision support, integration with the EHR                     |

## 3. PHI inventory

| Data                         | Elements                                         | Source            | Users               | Purpose                   | Retention                 | Location                   |
| ---------------------------- | ------------------------------------------------ | ----------------- | ------------------- | ------------------------- | ------------------------- | -------------------------- |
| Patient records              | Name, DOB, health card number, conditions, encounters, medications, allergies, observations | Clinical system (synthetic in MVP) | Clinicians (through tools) | Providing health care | Per health records policy (outside this system) | DynamoDB |
| Clinician chat history       | Questions and AI summaries that contain PHI      | Generated         | The clinician who created it | Continuity within a working session | 90 days | DynamoDB |
| PHI access log               | User, patient ID, data categories, time, session | Generated         | Auditors            | Accountability, PHIPA audit | 7 years                 | Audit bucket (Object Lock) |
| Model invocation logs        | Full prompts and responses                       | Generated         | Auditors            | Investigation, accountability | 7 years               | Audit bucket (Object Lock) |
| Audit query results          | Extracts of the PHI access log                   | Generated         | Auditors            | Investigation             | 1 day                     | App bucket (`athena-results/`) |
| Usage records                | User ID, tokens, cost (no content)               | Generated         | Finance             | Cost management           | ~13 months                | DynamoDB                   |

PHI is **never** stored in the knowledge base, application logs, metrics, dashboards or finance views.

## 4. Data flows

```mermaid
flowchart LR
  C[Clinician] -->|question| CHAT[Chat service]
  CHAT -->|tool call: one patient, one category| DB[(Patient records)]
  CHAT -->|access record| AUD[(Audit log, immutable)]
  CHAT -->|question + retrieved data| LLM[Bedrock model, Canada only]
  LLM -->|summary| CHAT
  CHAT -->|summary + disclaimer| C
  CHAT -->|conversation, 90 days| HIST[(Chat history)]
  LLM -.->|invocation log| AUD
  AUD -->|search, read-only| AUDITOR[Privacy officer]
```

PHI never leaves AWS, never leaves Canada, and is never sent to any internet service.

## 5. Analysis against PHIPA principles

| Principle / obligation                           | Assessment                                                                                                    | Status |
| ------------------------------------------------ | ------------------------------------------------------------------------------------------------------------- | :----: |
| **Authority for use**                            | Clinicians use PHI to provide health care, the purpose for which it was collected. The system adds no new purpose | ✅ |
| **Consent**                                      | Use within the custodian for providing care relies on the existing consent model (implied consent within the circle of care). No new consent is required for this use | ✅ |
| **Limiting use (minimum necessary)**             | Tools return one patient and one data category per call. Non-clinical roles never receive PHI. Finance and admin see no content | ✅ |
| **Agents**                                       | All users are employees acting as agents. Access by role. Agents are bound by the custodian's privacy policies and training | ✅ |
| **Electronic service provider (AWS)**            | AWS provides infrastructure and model hosting. Bedrock doesn't use customer prompts or outputs to train models. Requires a signed agreement covering PHIPA's electronic service provider obligations (Ontario Regulation 329/04) | ⚠️ Action R1 |
| **Safeguards**                                   | MFA, role-based access, encryption with customer-managed keys, private networking with no internet egress, immutable audit storage | ✅ |
| **Logging of PHI access**                        | Every access records who, which patient, what data and when. Records are immutable for 7 years and searchable by the privacy officer | ✅ |
| **Accuracy**                                     | AI summaries may contain errors. Mitigated by grounding in source records, a mandatory disclaimer, evaluation of faithfulness, and clinician verification. Summaries aren't stored as part of the health record | ⚠️ Accepted risk |
| **Individual access and correction**             | Chat summaries aren't part of the official health record. Access logs can support a patient's request for who accessed their records (export planned in backlog) | ✅ / backlog |
| **Openness**                                     | The custodian's public statement of information practices should mention AI-assisted tools used in care | ⚠️ Action R2 |
| **Retention and disposal**                       | Chat history deleted after 90 days. Audit records kept 7 years then expire. Query results expire after 1 day | ✅ |
| **Breach management**                            | Anomaly alerts, guardrail events and denied-access alerts go to the privacy officer. Breach response plan required (IPC and patient notification) | ⚠️ Action R3 |
| **Residency (organizational policy)**            | All storage and inference in Canada, enforced by IAM and verified before every deploy                         | ✅ |

## 6. Privacy risks and mitigations

Likelihood (L) and impact (I) rated Low / Medium / High.

| ID   | Risk                                                                 | L   | I   | Mitigations                                                                                   | Residual |
| ---- | -------------------------------------------------------------------- | --- | --- | --------------------------------------------------------------------------------------------- | -------- |
| P-01 | Clinician accesses records without a care need (snooping)            | M   | H   | Access logging, anomaly thresholds, hard limit, staff awareness that access is monitored     | Medium (accepted) |
| P-02 | Bulk extraction through a stolen account                             | L   | H   | MFA, single-patient tools, result caps, hourly hard limit, alerts                            | Low      |
| P-03 | PHI processed outside Canada                                         | L   | H   | Canada-only routes, IAM region deny, CI residency check                                      | Low      |
| P-04 | PHI exposed to non-clinical staff (DevOps, finance, admin)           | L   | M   | Role separation, guardrail masking for DevOps, aggregate-only finance data, admin has no PHI access | Low |
| P-05 | Inaccurate AI summary influences care                                | M   | H   | Grounding, disclaimer, faithfulness evaluation, clinician remains decision-maker             | Medium (accepted) |
| P-06 | PHI retained longer than needed in chat history                      | L   | M   | 90-day automatic expiry. Users can delete sessions                                           | Low      |
| P-07 | PHI leaks through logs or monitoring                                 | L   | M   | No content in logs. Sanitized errors. Log scanning in tests                                  | Low      |
| P-08 | Audit records tampered with to hide misuse                           | L   | H   | Object Lock (compliance mode), delete denied for all principals                              | Low      |
| P-09 | Privileged user grants themselves clinical access                    | L   | H   | Group changes logged and alerted to the privacy officer. Periodic access review              | Medium   |
| P-10 | Patients unaware AI is used with their information                   | M   | L   | Update the statement of information practices (R2)                                           | Low after R2 |
| P-11 | Model provider uses data for its own purposes                        | L   | H   | Bedrock doesn't train on customer data or share it with model providers. Electronic service provider agreement (R1) | Low |

## 7. Recommendations

| ID  | Recommendation                                                                                      | Owner             | Timing           |
| --- | --------------------------------------------------------------------------------------------------- | ----------------- | ---------------- |
| R1  | Confirm the AWS agreement covers PHIPA electronic service provider obligations, and record it        | Privacy officer   | Before go-live   |
| R2  | Update the public statement of information practices to mention AI-assisted record review           | Privacy officer   | Before go-live   |
| R3  | Write the breach response plan (containment, assessment, IPC and patient notification, evidence)    | Privacy officer + DevOps | Before go-live |
| R4  | Train clinicians: monitored access, disclaimer meaning, verifying summaries                         | Privacy officer   | Before go-live   |
| R5  | Run a quarterly review of group membership and anomaly alerts                                       | Privacy officer   | Ongoing          |
| R6  | Implement care-team scoping to move snooping from detection to prevention                           | Product owner     | Post-MVP         |
| R7  | Re-assess this PIA before adding internet egress, new data sources, patient-facing features or streaming | Product owner | On change        |

## 8. Approval

| Role            | Name | Decision | Date |
| --------------- | ---- | -------- | ---- |
| Privacy officer |      |          |      |
| Product owner   |      |          |      |
| Security lead   |      |          |      |

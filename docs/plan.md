# Development Plan: Internal DevOps Gen AI Assistant (MVP)

---

## Scope

- On-call DevOps engineer: uses the assistant to debug daily operational issues, with answers from the runbooks
- Admin: monitors app metrics and cost, gets a monthly cost report
- Audit team: read-only, who did what, when, under what condition
- Compliance: data in Canada; inputs and responses logged; guardrail on both
- Team: admin x1, DevOps engineers x10, audit team

Principle: make it work first. Cost is the critical factor. Detailed decisions are made per task.

---

## High-level Phases

| Phase                    | Goal                                         | Milestone                                         | Status   |
| ------------------------ | -------------------------------------------- | ------------------------------------------------- | -------- |
| Platform workflow        | platform roles; platform workflow            | terraform platform IAM roles; platform cicd       | Done     |
| DevOps assistant feature | DevOps backend; UI                           | runbooks; DevOps backend; UI                      | Done     |
| Logging & guardrail      | log inputs and responses; input/output guard | invocation logs; guardrail                        | Done     |
| Admin: metrics & cost    | app metrics; cost monitoring                 | metrics dashboard; cost dashboard; monthly report | Done     |
| Audit access             | read-only audit trail                        | audit role; activity trail (who, what, when)      |          |
| CI/CD workflow           | deploy all changes through the pipeline      | logging, guardrail, metrics and audit in CI/CD    |          |
| Cleanup & docs           | remove out-of-scope parts; concise docs      | README; design page; demo                         |          |
| Evaluation (optional)    | model, prompt and RAG evaluation             | after the core features are complete              | Optional |

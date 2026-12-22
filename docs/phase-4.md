# Phase 4 - Logging & guardrail

---

## Goal

- log inputs and responses;
- input/output guard

**Done when:** a question and its answer are logged with who asked; harmful or sensitive input and output are blocked.


---

## Tasks

| #   | Task               | Goal                                      | Status |
| --- | ------------------ | ----------------------------------------- | ------ |
| T1  | Create log storage | encrypted log storage, retention          |        |
| T2  | Log model calls    | inputs and responses logged, with user ID |        |
| T3  | Create guardrail   | input and output filters                  |        |
| T4  | Apply guardrail    | chat backend uses the guardrail           |        |
| T5  | Close logging gaps | API access logs, tracing                  |        |
| T6  | Extend CI/CD       | deploy logging and guardrail to `dev`     |        |
| T7  | Test end to end    | logged and blocked prompts in `dev`       |        |

---

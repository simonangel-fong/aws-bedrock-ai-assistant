# Phase 7 - Cleanup & docs
- [Phase 7 - Cleanup \& docs](#phase-7---cleanup--docs)
  - [Goal](#goal)
  - [Tasks](#tasks)
  - [Cleanup list](#cleanup-list)
  - [Decisions](#decisions)

---

## Goal

- repo holds only what the MVP uses
- docs short enough to read: README, one design page, commands
- demo shows the four roles: DevOps engineer, admin, audit, compliance

**Done when:** a new reader understands the project from the README alone, and can follow the demo without help.

---

## Tasks

| #   | Task               | Goal                                                                      | Status |
| --- | ------------------ | ------------------------------------------------------------------------- | ------ |
| T1  | Remove leftovers   | items in the cleanup list gone; pipeline plans show no unexpected changes |        |
| T2  | Shorten docs       | phase docs: decisions and commands kept, account details removed          | Done   |
| T3  | Create design page | architecture diagram, request flow, security, cost, known limits          | Done   |
| T4  | Write README       | under one minute to scan: result, skills, diagram, links; screenshot      |        |
| T5  | Prepare demo       | script of about 5 minutes, tested on `dev`; screenshots                   |        |

---

## Cleanup list

| Item                                                        | Action                               |
| ----------------------------------------------------------- | ------------------------------------ |
| References to missing docs (ADR-001, threat T-17, `ci.yml`) | correct or remove                    |
| "until the project KMS key exists" (6 places)               | the key exists: give the real reason |
| `terraform/modules` in both workflows and `ci-cd.md`        | remove, the folder doesn't exist     |
| Branch `pr/ai-assistant-to-master`                          | delete after checking it is merged   |
| Phase 1 tasks T5 to T7, not finished                        | move to the evaluation phase         |

---

## Decisions

| Topic             | Proposal                                                                                |
| ----------------- | --------------------------------------------------------------------------------------- |
| Model evaluation  | keep code, roles and bucket: optional phase, no cost when idle; marked unfinished       |
| README readers    | recruiters and HR: plain language, result and screenshot first, technical detail linked |
| `v2-agentcore.md` | keep, linked from the README as a future idea                                           |
| Diagrams          | draw.io, `docs/images/*.drawio.svg`: picture and editable source in one file            |
| Phase docs        | keep as project history, not needed to understand the project                           |
| Demo              | live on `dev` with synthetic data; screenshots as backup, no video                      |

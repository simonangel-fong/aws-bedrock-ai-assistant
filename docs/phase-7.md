# Phase 7 - CI/CD workflow
- [Phase 7 - CI/CD workflow](#phase-7---cicd-workflow)
  - [Goal](#goal)
  - [Tasks](#tasks)
  - [Current state](#current-state)
  - [Decisions](#decisions)

---

## Goal

- all dev changes deployed through the pipeline, including logging, guardrail, metrics and audit
- platform changes: planned and approved in the pipeline; admin-only parts still applied locally first
- each deploy checked automatically

**Done when:** dev is rebuilt from `master` by the pipeline alone, and the deploy check passes.

---

## Tasks

| #   | Task                     | Goal                                                              | Status |
| --- | ------------------------ | ----------------------------------------------------------------- | ------ |
| T1  | Release phases 4 to 6    | merged to `master`; pipeline plans show no changes in both roots  |        |
| T2  | Show plan before merge   | plan of the changed roots on each pull request, read-only role    |        |
| T3  | Add deploy check         | after each deploy: cited answer, blocked question, logs arriving  |        |
| T4  | Rebuild dev in pipeline  | destroy and apply dev with `gh-dev` only; missing permissions fixed |        |

---

## Current state

| Area               | State                                                                          |
| ------------------ | ------------------------------------------------------------------------------ |
| Pipelines          | code check, apply and destroy exist                                            |
| Phases 4 to 6      | applied locally, not merged: `master` is behind the deployed resources         |
| Platform approval  | given before the plan runs, so the reviewer can't see the changes              |
| Deploy check       | none; `tests/live/check_chat.py` is run by hand                                |
| `gh-dev`           | not yet tested creating the guardrail, encrypted logs, dashboard and alarms    |

- Until T1 is merged, don't run `cd-terraform-apply` by hand: it would apply the old `master` and undo phases 4 to 6

---

## Decisions

| Topic         | Proposal                                                                                   |
| ------------- | ------------------------------------------------------------------------------------------ |
| Tool          | keep GitHub Actions and Terraform, no new service                                          |
| Plan role     | new `gh-plan`: reads settings and state, no access to chat logs or chat table; admin creates it |
| Deploy check  | a few fixed questions, not the full test set; a failure fails the run                      |
| Rollback      | revert the pull request, the pipeline deploys the previous version                         |
| Dev rebuild   | deletes the users, chat history, and API and Lambda logs; the web address changes          |
| Environments  | `dev` only; production is out of scope                                                     |

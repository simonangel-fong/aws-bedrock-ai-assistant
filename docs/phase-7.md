# Phase 7 - CI/CD workflow
- [Phase 7 - CI/CD workflow](#phase-7---cicd-workflow)
  - [Goal](#goal)
  - [Tasks](#tasks)
  - [Current state](#current-state)
  - [Deploy check](#deploy-check)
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
| T1  | Release phases 4 to 6    | merged to `master`; pipeline plans show no changes in both roots  | Done   |
| T2  | Show plan before merge   | plan of the changed roots on each pull request, read-only role    | Done   |
| T3  | Add deploy check         | after each deploy: cited answer, blocked question, logs arriving  | Done   |
| T4  | Rebuild dev in pipeline  | destroy and apply dev with `gh-dev` only; missing permissions fixed | Done   |

---

## Current state

| Area               | State                                                                          |
| ------------------ | ------------------------------------------------------------------------------ |
| Pipelines          | code check, plan, apply and destroy                                            |
| Phases 4 to 6      | released through the pipeline, no changes in both roots                        |
| Platform approval  | given before the apply job plans; the plan is shown on the pull request (T2)   |
| Deploy check       | `tests/live/check_deploy.py` after each `dev` deploy (T3)                      |
| `gh-dev`           | rebuilt all of `dev` (64 resources) on 2026-12-24, no permission missing (T4)  |

---

## Deploy check

| Check              | Expected                                                        |
| ------------------ | --------------------------------------------------------------- |
| Web page           | 200                                                             |
| API needs sign-in  | 401 without a token                                             |
| Cited answer       | answer cites `RB-001`, not cut off                              |
| Blocked question   | question with a fake AWS key blocked by the guardrail           |
| Chat log           | both requests logged with guardrail result, no question text    |
| Model log delivery | Bedrock delivery metric recorded                                |

- Questions go straight to the Lambda: signing in needs MFA, so a full signed-in chat is not covered
- The delivery metric covers the whole account; `gh-dev` can't read the log bucket
- The test chat is deleted; each run adds a cited answer and a blocked question to the metrics

- Test

```sh
export CHAT_FUNCTION=$(terraform -chdir=terraform/envs/dev output -raw chat_function_name)
export CHAT_TABLE=$(terraform -chdir=terraform/envs/dev output -raw chat_table_name)
export WEB_URL=$(terraform -chdir=terraform/envs/dev output -raw web_url)

# about 2 minutes, the delivery metric arrives late
uv run tests/live/check_deploy.py

# 6/6 passed

# must fail: wrong runbook expected
uv run tests/live/check_deploy.py --runbook RB-002 --log-seconds 0
```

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

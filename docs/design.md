# Design

- [Design](#design)
  - [Summary](#summary)
  - [Architecture](#architecture)
  - [Life of a question](#life-of-a-question)
  - [Security and compliance](#security-and-compliance)
  - [Operations](#operations)
  - [Cost](#cost)
  - [Key decisions](#key-decisions)
  - [Known limits](#known-limits)

---

## Summary

On-call engineers lose time searching for the right runbook during an incident. This assistant answers their questions from the company's runbooks and names the runbook it used. If no runbook fits, it says so.

It is designed for a healthcare organization in Canada: data stays in Canada, every question and answer is logged, and harmful or secret content is blocked. It has no access to patient data.

---

## Architecture

![Architecture: the engineer uses a web page, the chat backend searches the runbooks and calls the model in Amazon Bedrock, and all activity is logged](images/architecture.drawio.svg)

| Part                  | Role                                                         |
| --------------------- | ------------------------------------------------------------ |
| CloudFront, S3        | web page; one address for the page and the API               |
| Cognito               | sign-in with password and authenticator app                  |
| API Gateway, Lambda   | chat API and backend (Python)                                |
| Bedrock               | guardrail, runbook search (Knowledge Base), Claude Haiku 5.5 |
| DynamoDB              | chat history                                                 |
| CloudWatch, SNS       | logs, metrics, dashboard, email alerts                       |
| CloudTrail, S3, Athena | who did what; encrypted logs; audit queries                 |

No servers to manage. All infrastructure is Terraform, in two parts: `platform` (roles, logs, audit, budget) and `dev` (the app).

---

## Life of a question

![Life of a question: sign-in, checks, runbook search, answer, check of the answer, saved and shown](images/question-flow.drawio.svg)

- A cited answer takes about 5 seconds.
- Runbook search: up to 3 runbooks, only above a minimum score measured with test questions. A weak match is worse than none.
- Follow-up questions such as "what next?" reuse the runbooks cited earlier in the chat.
- An answer without a runbook is marked: "Not from internal runbooks. Verify before applying."

---

## Security and compliance

| Need             | How it is met                                                                                      |
| ---------------- | -------------------------------------------------------------------------------------------------- |
| Data in Canada   | data stored in `ca-central-1`; the model runs in Canadian regions only, enforced by permissions     |
| Access           | accounts created by the admin, MFA required, `devops` group only                                   |
| Harmful content  | guardrail on question and answer: attacks on the prompt, harmful content, secrets; emails and phones masked |
| Questions logged | question, answer and user ID, encrypted, kept 60 days                                              |
| Audit trail      | AWS changes and access to chat data, kept 1 year; changed or deleted log files can be detected     |
| Least privilege  | the backend can use one model, one knowledge base and one chat table                               |
| No stored keys   | the pipeline gets short-lived AWS access from GitHub (OIDC), one role per job                      |

- Blocked questions: the log shows who, when and the result, never the text.
- The web page and API traffic pass through CloudFront, a global network. Chat answers are not cached there.

---

## Operations

- **Dashboards:** usage, errors, speed, cited and blocked answers; cost by service, with a monthly report by email
- **Alerts:** failed requests, slow answers, chats not saved, model cost, monthly budget
- **Changes:** each pull request is checked and shows what will change in AWS; after the merge, the pipeline deploys
- **Check after each `dev` deploy:** web page, sign-in, a cited answer, a blocked question, and the logs. A failure marks the run as failed; the new version stays live until it is reverted.
- **Recovery:** the pipeline rebuilt `dev` from nothing, 64 resources in one run. Users and chat history are not restored.

Details: [CI/CD](ci-cd.md), [metrics and cost](phase-5.md), [audit](phase-6.md)

---

## Cost

Actual cost, December 1 to 23, 2026: about **USD 0.43**. More than half was early model evaluation, not the assistant. Billing data can be a day late.

Estimate per question, before tax:

| Item                                   | USD        |
| -------------------------------------- | ---------- |
| Guardrail (about 4 text units)         | 0.0010     |
| Claude Haiku 5.5 (about 1,600 tokens)  | 0.0005     |
| Runbook search                         | 0.0001     |
| **Total**                              | **0.0016** |

For 10 engineers asking 10 questions a day, 22 days a month: 2,200 questions, about USD 3.50. The encryption key adds USD 1, small items such as storage and requests a little more: **about USD 5 a month**.

Nothing runs when nobody asks, so an idle month costs little more than the key.

---

## Key decisions

| Choice                               | Why                                                          | Given up                                             |
| ------------------------------------ | ------------------------------------------------------------ | ---------------------------------------------------- |
| Claude Haiku 5.5                     | can run in Canada only, low price                            | not yet proven best: the model comparison is unfinished |
| S3 Vectors for the search            | pay per use, no hourly cost                                  | advanced search features of a search engine          |
| Own backend instead of a ready-made agent | full control of checks, citations and logs              | more code to maintain                                |
| Whole runbook as one search result   | steps and warnings stay together                             | runbooks must stay short                             |
| Answer shown when complete           | the whole answer is checked before anyone sees it            | no word-by-word display; answers limited to about 28 seconds |
| Reviewer approves role and log changes | the most sensitive part is never changed automatically     | slower releases                                      |

---

## Known limits

- One environment, `dev`, with synthetic runbooks. No production environment.
- The comparison of 4 models was started, not finished.
- Access for the audit team is designed ([IAM design](phase-6.md#production-design-iam)), not built. The admin runs the queries today.
- The check after a deploy asks the backend directly. Sign-in followed by a chat is tested by hand.
- A failed deploy is not rolled back automatically.
- The assistant gives advice only. It can't look at systems or change them; an idea for that is in [v2](v2-agentcore.md).

# DevOps AI Assistant on `Amazon Bedrock`

> End-to-end GenAI Assistant with RAG.

A serverless **RAG assistant** that helps engineers fix outages faster: it answers questions from the company's own runbooks and cites the one it used. Built with `Amazon Bedrock`, `Claude`, `AWS Lambda`, `Terraform`, and `GitHub Actions`.

![Amazon Bedrock](https://img.shields.io/badge/Amazon%20Bedrock-FF9900?style=flat-square) ![Claude](https://img.shields.io/badge/Claude%20Haiku%205.5-D97757?style=flat-square&logo=claude&logoColor=white) ![Knowledge Bases](https://img.shields.io/badge/Knowledge%20Bases-FF9900?style=flat-square) ![Guardrails](https://img.shields.io/badge/Guardrails-FF9900?style=flat-square) ![S3 Vectors](https://img.shields.io/badge/S3%20Vectors-569A31?style=flat-square) ![Python](https://img.shields.io/badge/Python-3776AB?style=flat-square&logo=python&logoColor=white) ![JavaScript](https://img.shields.io/badge/JavaScript-F7DF1E?style=flat-square&logo=javascript&logoColor=black)

![AWS](https://img.shields.io/badge/AWS-FF9900?style=flat-square) ![AWS Lambda](https://img.shields.io/badge/AWS%20Lambda-FF9900?style=flat-square) ![API Gateway](https://img.shields.io/badge/API%20Gateway-FF4F8B?style=flat-square) ![DynamoDB](https://img.shields.io/badge/DynamoDB-4053D6?style=flat-square) ![Cognito](https://img.shields.io/badge/Cognito-DD344C?style=flat-square) ![CloudFront](https://img.shields.io/badge/CloudFront-8C4FFF?style=flat-square) ![CloudWatch](https://img.shields.io/badge/CloudWatch-FF4F8B?style=flat-square) ![Cloudflare](https://img.shields.io/badge/Cloudflare-F38020?style=flat-square&logo=cloudflare&logoColor=white)

![Terraform](https://img.shields.io/badge/Terraform-7B42BC?style=flat-square&logo=terraform&logoColor=white) ![GitHub Actions](https://img.shields.io/badge/GitHub%20Actions-2088FF?style=flat-square&logo=githubactions&logoColor=white) ![GitHub](https://img.shields.io/badge/GitHub-121011?style=flat-square&logo=github&logoColor=white) ![pre-commit](https://img.shields.io/badge/pre--commit-FAB040?style=flat-square&logo=precommit&logoColor=black) ![Pytest](https://img.shields.io/badge/Pytest-0A9EDC?style=flat-square&logo=pytest&logoColor=white)

- [DevOps AI Assistant on `Amazon Bedrock`](#devops-ai-assistant-on-amazon-bedrock)
  - [Business Challenge](#business-challenge)
  - [Live demo](#live-demo)
  - [Architecture](#architecture)
  - [AI Engineering](#ai-engineering)
    - [Evaluation Results](#evaluation-results)
  - [Cloud Engineering](#cloud-engineering)
    - [Infrastructure as Code](#infrastructure-as-code)
    - [Platform Capabilities](#platform-capabilities)
    - [Monitoring in Action](#monitoring-in-action)
  - [DevOps Engineering](#devops-engineering)
    - [CI/CD Pipelines with `GitHub Actions`](#cicd-pipelines-with-github-actions)
    - [Delivery Controls](#delivery-controls)
  - [Roadmap](#roadmap)
  - [Documentation](#documentation)

---

## Business Challenge

During an outage, the fix is often already written in a **runbook**, but on-call engineers lose time finding the right one. A general AI chatbot is fast, but it doesn't know the company's systems and can't show its source.

> How do teams get <u>fast</u> answers that they can also <u>trust</u>?

This project addresses that challenge by building an end-to-end GenAI assistant with **3 engineering perspectives**:

1. `AI Engineering`: retrieve, generate, guard, and evaluate the answers.
2. `Cloud Engineering`: run a secure, monitored, serverless application on `AWS`.
3. `DevOps Engineering`: automate infrastructure and application delivery with `Terraform` and `GitHub Actions`.

---

## Live demo

Website (sign-in required): <https://assistant.arguswatcher.net>

- Homepage
  ![demo_01](./docs/images/demo_01.png)

- Sign-in
  ![demo_02](./docs/images/demo_02.png)

- Ask question
  ![demo_03](./docs/images/demo_03.png)

- Answer citing runbooks
  ![demo_04](./docs/images/demo_04.png)

_Personal project. The company and its runbooks are made up._

---

## Architecture

- Architecture Diagram

![Architecture](./docs/images/architecture.drawio.svg)

- Repository Layout

```text
aws-bedrock-ai-assistant/
├── .github/
│   └── workflows/          # CI/CD and evaluation workflows
├── app/                    # Chat backend (Lambda)
├── web/                    # Web UI
├── sample-data/            # Runbooks for the knowledge base
├── evaluation/             # Retrieval and generation evaluation
├── prompt-optimization/    # Prompt optimization input and prompts
├── terraform/
│   └── envs/
│       ├── platform/       # CI roles, logging, audit, cost
│       └── dev/            # Application environment
├── tests/                  # Unit and live tests
├── docs/                   # Detailed implementation documentation
└── README.md               # Project overview and documentation index
```

---

## AI Engineering

![How a question is answered](./docs/images/question-flow.drawio.svg)

| #   | AI Stage            | Components / Technologies                                                                       |
| --- | ------------------- | ----------------------------------------------------------------------------------------------- |
| 1   | Data preparation    | Runbooks stored in `S3`; embedded with `Titan Text Embeddings V2`                               |
| 2   | Retrieval           | `Bedrock Knowledge Bases` on `S3 Vectors`; up to 3 runbooks, good matches only                  |
| 3   | Generation          | `Claude Haiku 5.5`; cites the runbook, or states that none was used                             |
| 4   | Safety              | `Bedrock Guardrails`: blocks prompt attacks, harmful content, and secrets; masks PII in answers |
| 5   | Prompt optimization | `Bedrock Advanced Prompt Optimization`: one candidate prompt per model                          |
| 6   | Evaluation          | `Bedrock Evaluations`, with `Claude Sonnet 4.6` as the judge                                    |

---

### Evaluation Results

- **Retrieval**: the right runbook ranked first for 17 of 17 questions. A reranker scored about the same at a higher cost, so the default search was selected.

- **Generation**: 4 model and prompt combinations, compared on 17 questions

| Metric                   | **Haiku 5.5, current (selected)** | Haiku 5.5, optimized | Nova Lite, current | Nova Lite, optimized |
| ------------------------ | --------------------------------- | -------------------- | ------------------ | -------------------- |
| Correctness              | 0.94                              | 0.91                 | 0.50               | 0.56                 |
| Completeness             | 0.96                              | 0.91                 | 0.56               | 0.61                 |
| Faithfulness             | 0.81                              | 0.88                 | 0.90               | 0.85                 |
| Citation precision       | 1.00                              | 1.00                 | 1.00               | 1.00                 |
| **Average**              | **0.93**                          | 0.92                 | 0.74               | 0.76                 |
| Median answer time       | 4.8 s                             | 5.3 s                | 1.8 s              | 2.0 s                |
| Cost per 1,000 questions | $0.57                             | $0.89                | $0.10              | $0.17                |

- **Decision**: `Claude Haiku 5.5` with the current prompt. It matches the optimized prompt on quality at a lower cost.

---

## Cloud Engineering

### Infrastructure as Code

AWS infrastructure is managed with **Terraform**:

- using an **`S3` remote backend**
- split into 2 roots: `platform` (CI roles, logging, audit, cost) and `dev` (application)
- integrating `GitHub Actions` for `fmt`, `validate`, `plan`, and `apply`.

---

### Platform Capabilities

| Capability | AWS Services / Tools                              | Purpose                                                 |
| ---------- | ------------------------------------------------- | ------------------------------------------------------- |
| Compute    | Lambda                                            | Serverless chat backend                                 |
| Storage    | S3, S3 Vectors, DynamoDB                          | Web page, runbooks, vector index, and chat history      |
| Networking | CloudFront, API Gateway, ACM, Cloudflare DNS      | HTTPS delivery, API throttling, and custom domain       |
| Security   | Cognito, IAM, KMS, Guardrails                     | Sign-in, limited access, encryption, and content checks |
| Monitoring | CloudWatch, X-Ray, SNS                            | Logs, traces, metrics dashboard, and email alerts       |
| Audit      | CloudTrail, Athena, Bedrock invocation logs       | Who did what and when; prompts and answers kept 60 days |
| Cost       | Budgets, cost allocation tags, Billing dashboards | Budget alerts, cost by service, and a monthly report    |

---

### Monitoring in Action

- Email alert: server errors

![sns_email](./docs/images/sns_email.png)

---

## DevOps Engineering

### CI/CD Pipelines with `GitHub Actions`

| Pipeline               | Key Steps                                                    | Purpose                                      |
| ---------------------- | ------------------------------------------------------------ | -------------------------------------------- |
| `ci-code-check`        | `pre-commit`, `checkov`, `fmt`, `validate`, lint, unit tests | Check code quality and security              |
| `ci-terraform-plan`    | Detect changes, `plan`                                       | Show what a pull request changes in `AWS`    |
| `cd-terraform-apply`   | `plan`, `apply`, index runbooks, check deploy                | Deploy infrastructure, backend, UI, runbooks |
| `cd-terraform-destroy` | Typed confirmation, `plan`, `destroy`                        | Remove the `dev` environment                 |
| `eval-retrieval`       | Run evaluation jobs, compare scores                          | Evaluate the **search** method               |
| `prompt-optimization`  | Run optimization job, compare prompts                        | Create candidate **prompts**                 |
| `eval-generation`      | Generate answers, run evaluation jobs, compare scores        | Evaluate the **model** and prompt            |

- Generation evaluation with `GitHub Actions` (a later run than the results above; scores vary slightly)
  ![pipeline_generation_eval](./docs/images/pipeline_generation_eval.png)

- `Terraform` plan on a pull request
  ![pipeline_tf_plan](./docs/images/pipeline_tf_plan.png)

---

### Delivery Controls

- **No stored AWS keys**: workflows sign in with `OIDC`, with a separate role for each purpose.
- **Protected `master`**: changes go through a pull request and must pass the code check.
- **Manual approval**: required before `platform` changes are applied.
- **Live check after each deploy**: tests the web page, sign-in, a cited answer, a blocked question, and the logs.

---

## Roadmap

| Stage                 | Focus                                                                                                      |
| --------------------- | ---------------------------------------------------------------------------------------------------------- |
| **v1 — current**      | Answer questions from the runbooks, with guardrails, evaluation, monitoring, and CI/CD                     |
| **v2 — DevOps agent** | Diagnose a live application with `Bedrock AgentCore`: collect evidence, find the root cause, open an issue |

---

## Documentation

Detailed implementation guides:

- AI Engineering
  - [Bedrock Knowledge Bases](./docs/dev/kb.md)
  - [Retrieval Evaluation](./docs/dev/retrieval.md)
  - [Prompt Optimization](./docs/dev/prompt_optimize.md)
  - [Generation Evaluation](./docs/dev/generation.md)
  - [Guardrail](./docs/dev/guardrail.md)
- Cloud Engineering
  - [Infrastructure with `Terraform`](./docs/terraform.md)
  - [Backend: Lambda, DynamoDB](./docs/dev/backend.md)
  - [Frontend: API Gateway, Cognito, CloudFront, Cloudflare](./docs/dev/frontend.md)
  - [Logs and Traces](./docs/dev/logging.md)
  - [Metrics and Dashboard](./docs/dev/metric.md)
  - [Alerts](./docs/dev/alert.md)
  - [Audit](./docs/dev/audit.md)
  - [Cost](./docs/dev/cost.md)
- DevOps Engineering
  - [CI/CD Pipelines](./docs/ci-cd.md)

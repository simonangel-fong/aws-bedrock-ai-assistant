# DevOps AI Assistant

An AI assistant that helps engineers fix system outages faster. It answers questions from the company's own guides and names the guide it used.

**Live demo:** _coming soon_

<!-- Screenshot: save as docs/images/screenshot.png, then uncomment the next line.
![An engineer asks about a website error and gets step-by-step help, with its source](docs/images/screenshot.png)
-->

## Results

- **Fast:** answers in about 5 seconds
- **Low cost:** about USD 5 a month for a team of 10 (estimate)
- **Safe:** secure sign-in, harmful content and passwords blocked, data kept in Canada
- **Reliable:** every release is tested automatically; the whole system can be rebuilt in one run

## Skills shown

| Skill                 | Used for                                               |
| --------------------- | ------------------------------------------------------ |
| Generative AI         | Amazon Bedrock, Claude, answers from company documents |
| Cloud                 | AWS serverless: Lambda, API Gateway, DynamoDB, Cognito |
| Automation            | Terraform, GitHub Actions (CI/CD)                      |
| Security & compliance | access control, encryption, audit trail                |
| Monitoring & cost     | dashboards, alerts, monthly cost report                |
| Programming           | Python, JavaScript                                     |

## How it works

![An engineer uses a web page; the assistant searches the guides, writes an answer with AI, and logs all activity](docs/images/architecture.drawio.svg)

**For engineers:** [design](docs/design.md) · [CI/CD](docs/ci-cd.md) · [Terraform](docs/terraform.md) · [project plan](docs/plan.md) · [next version](docs/v2-agentcore.md)

_Personal project. The company and its guides are made up._


Development

- Model, Prompt, RAG
  - [Retrieval Evaluation](./docs/dev/retrieval.md)
  - [Prompt optimization](./docs/dev/prompt_optimize.md)
  - [Generation Evaluation](./docs/dev/generation.md)
  - [Bedrock Knowledge Bases](./docs/dev/kb.md)
  - [Guardrail](./docs/dev/guardrail.md)
- Application
  - [Backend - Lambda & DynamoDB](./docs/dev/backend.md)
  - [Frontend - API Gateway, Cognito, Cloudfront, Cloudflare](./docs/dev/frontend.md)
- Monitoring
  - [Log & Trace](./docs/dev/logging.md)
  - [Metric & Dashboard](./docs/dev/metric.md)
  - [Cost](./docs/dev/cost.md)
  - [Alert](./docs/dev/alert.md)
  - [Audit](./docs/dev/audit.md)

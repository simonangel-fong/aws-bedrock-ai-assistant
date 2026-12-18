# PRD: Bedrock AI Assistant

|              |                          |
| ------------ | ------------------------ |
| Status       | Draft v0.1               |
| Owner        | simonangel-fong          |
| Last updated | 2026-12-18               |
| Source       | [project.md](project.md) |

---

## 1. Summary

A multi-tenant AI chat assistant built on Amazon Bedrock and serverless AWS services, managed with Terraform and shipped through CI/CD. Users sign in, chat with a streaming assistant, and pick an assistant role. Each role has its own prompt, knowledge base and tools. Access is split into **Free** and **Premium** tiers. Free users get usage quotas and only the general role. Premium users unlock the DevOps role, the reference knowledge base and web search.

The project also serves as a reference build for running an LLM app in production: guardrails, per-user quotas, observability, prompt/model/KB changes delivered through a pipeline, and load testing.

## 2. Goals and non-goals

### Goals

- G1: Deliver a working, authenticated chat assistant with streaming responses and persistent history.
- G2: Enforce tier-based access and usage limits per user, server-side.
- G3: Ground DevOps answers in curated runbooks and reference docs (RAG over Bedrock Knowledge Bases).
- G4: Make model, prompt, guardrail and KB changes through version control and CI/CD, not the console.
- G5: Provide operational visibility (usage, latency, errors, cost, guardrail hits) on a dashboard.
- G6: Show capacity and limits through repeatable load tests.

### Non-goals (v1)

- Bedrock AgentCore (Memory, Gateway, Identity). It's covered by a separate project.
- Payment and billing integration. Tier is assigned by an admin or set manually.
- Mobile apps and multi-language UI.
- Fine-tuning or custom model training.
- Multi-region or active-active deployment.

## 3. Users and personas

| Persona                        | Tier    | Needs                                                                                          |
| ------------------------------ | ------- | ---------------------------------------------------------------------------------------------- |
| Casual user                    | Free    | General Q&A, trying the demo tasks (e.g. travel planner)                                       |
| DevOps engineer                | Premium | Troubleshooting help grounded in runbooks, Linux/Ubuntu debugging, current info via web search |
| Operator/admin (project owner) | n/a     | Set user tiers, watch usage and cost, ship prompt/model/KB changes safely                      |

## 4. Key features

| #   | Feature                                       |         Free          |    Premium     |
| --- | --------------------------------------------- | :-------------------: | :------------: |
| F1  | User sign-up/login                            |          ✅           |       ✅       |
| F2  | Tiers and usage quotas                        |        Limited        | Higher limits  |
| F3  | Assistant role: General                       |          ✅           |       ✅       |
| F4  | Assistant role: DevOps                        |          ❌           |       ✅       |
| F5  | KB: DevOps runbooks                           | ❌ (DevOps role only) |       ✅       |
| F6  | KB: Reference docs                            |          ❌           |       ✅       |
| F7  | Prompt templates and demo tasks               |          ✅           |       ✅       |
| F8  | Streaming responses                           |          ✅           |       ✅       |
| F9  | Sessions and persistent history               |          ✅           |       ✅       |
| F10 | Tool: web search                              |          ❌           |       ✅       |
| F11 | Guardrails                                    |    ✅ (always on)     | ✅ (always on) |
| F12 | Monitoring dashboard                          |         Admin         |     Admin      |
| F13 | CI/CD for app, model, prompts, guardrails, KB |          n/a          |      n/a       |
| F14 | Load testing                                  |          n/a          |      n/a       |

## 5. Functional requirements

Priority: **P0** = required for MVP, **P1** = required for v1, **P2** = nice to have.

### F1: Authentication

- FR-1.1 (P0): Users sign up and sign in with email and password through Amazon Cognito user pools.
- FR-1.2 (P0): Every API call needs a valid JWT. API Gateway validates it with a Cognito authorizer.
- FR-1.3 (P0): The user's tier is stored as a Cognito group (`free`, `premium`) and read from the token claims.
- FR-1.4 (P1): An admin can change a user's tier without redeploying.
- FR-1.5 (P2): Social login (Google).

### F2: Tiers and quotas

- FR-2.1 (P0): **Free tier:** up to **10 requests** or **10,000 tokens** (input + output combined) per user per day, whichever runs out first.
- FR-2.2 (P0): **Premium tier:** higher limits, set in config (proposed: 200 requests / 500k tokens per day).
- FR-2.3 (P0): Quotas are enforced server-side before calling Bedrock. Token usage is recorded from the Bedrock response `usage` field after each call.
- FR-2.4 (P0): When a quota is exceeded, the API returns `429` with a clear message and the reset time.
- FR-2.5 (P1): API Gateway usage plans/throttling add per-tier rate limits (requests per second, bursts) on top of the daily quota.
- FR-2.6 (P1): Users can see their remaining quota in the UI or API.
- FR-2.7 (P0): Requests for Premium-only features from Free users return `403` and never reach Bedrock.

### F3/F4: Assistant roles

- FR-3.1 (P0): A role is a config bundle: system prompt, allowed KBs, allowed tools, model ID, inference parameters, minimum tier.
- FR-3.2 (P0): **General** role: general-purpose assistant, no KB, no tools.
- FR-3.3 (P1): **DevOps** role (Premium): DevOps/SRE persona, grounded in the runbook KB (and the reference KB), web search enabled.
- FR-3.4 (P0): The role is chosen per session and saved with the session.

### F5/F6: Knowledge bases (RAG)

- FR-5.1 (P1): **DevOps runbook KB:** Bedrock Knowledge Base with an S3 data source holding runbook documents.
- FR-5.2 (P1): **Reference KB** (Premium): a separate KB for reference docs.
- FR-5.3 (P1): Answers grounded in a KB include citations (document name/link).
- FR-5.4 (P1): Ingestion runs from CI/CD when source docs change (see F13).

### F7: Prompts and demo tasks

- FR-7.1 (P0): System prompts are kept in version control (or Bedrock Prompt Management) and versioned. They are never hardcoded in Lambda code.
- FR-7.2 (P1): Demo prompt templates users can start from:
  - **Travel planner** (General role): itinerary planning with structured output.
  - **Debug on Ubuntu** (DevOps role): step-by-step troubleshooting of a Linux issue.
- FR-7.3 (P2): Users can pick a demo template from the UI to start a new session.

### F8: Streaming

- FR-8.1 (P0): Responses stream token by token to the client (Bedrock `ConverseStream`).
- FR-8.2 (P0): Time to first token is measured and reported (see NFRs).
- FR-8.3 (P1): A client disconnect stops generation, and the tokens generated so far still count toward the quota.

### F9: Sessions and history

- FR-9.1 (P0): Users can create, list, rename and delete chat sessions.
- FR-9.2 (P0): Messages are stored in DynamoDB (keyed by user ID and session ID) and survive across logins and devices.
- FR-9.3 (P0): Conversation context sent to the model is capped (last N turns or a token budget) so long chats don't blow up cost.
- FR-9.4 (P1): A configurable retention period (TTL) applies to history. Users can delete their history.
- FR-9.5 (P2): Older turns are summarized to keep long sessions in context.

### F10: Tools (web search)

- FR-10.1 (P1): A `web_search` tool is offered to the model through Converse API tool use, for Premium roles only.
- FR-10.2 (P1): The tool calls an external search API. Its API key is stored in AWS Secrets Manager.
- FR-10.3 (P1): Tool calls and results are logged. Each request has a cap on tool-call iterations (e.g. 3).

### F11: Guardrails

- FR-11.1 (P0): A Bedrock Guardrail is applied to every model call (input and output). It covers content filters, denied topics, and PII detection/masking.
- FR-11.2 (P1): Prompt-attack (jailbreak/injection) filtering is turned on.
- FR-11.3 (P0): Blocked requests return a friendly message, and the block is logged as a metric.
- FR-11.4 (P0): The guardrail config is managed in Terraform and versioned.

### F12: Monitoring

- FR-12.1 (P0): A CloudWatch dashboard shows requests, errors, latency (p50/p95/p99), time to first token, token usage, and estimated cost per tier.
- FR-12.2 (P1): It also shows guardrail interventions, quota rejections (429), throttling, tool calls, and KB retrieval latency.
- FR-12.3 (P1): Bedrock model invocation logging is enabled (to S3/CloudWatch, with access restricted).
- FR-12.4 (P1): Alarms fire on error rate, Bedrock throttling, and a daily cost threshold (SNS email).
- FR-12.5 (P2): Distributed tracing with AWS X-Ray.

### F13: CI/CD

- FR-13.1 (P0): GitHub Actions authenticates to AWS with OIDC (no long-lived keys).
- FR-13.2 (P0): On PR: `terraform fmt/validate/plan`, lint, unit tests. On merge: apply to the target environment.
- FR-13.3 (P1): Each of these is config-driven and deployed through the pipeline:
  - **Model selection:** model ID and parameters per role.
  - **Prompts:** system prompts and templates.
  - **Guardrail:** policy definition and version.
  - **KB:** document sync to S3 plus an ingestion job.
  - **App features:** Lambda/API code and feature flags.
- FR-13.4 (P1): A prompt/model evaluation gate: a small golden set of questions runs against the changed config and the pipeline fails on regression.
- FR-13.5 (P2): Separate `dev` and `prod` environments with manual approval for prod.

### F14: Load testing

- FR-14.1 (P1): A repeatable load test script (k6 or Locust) simulates concurrent users across both tiers.
- FR-14.2 (P1): Results record throughput, p95 latency, time to first token, error/429 rates, and the point where Bedrock throttles.
- FR-14.3 (P1): Load tests check that quotas and throttling hold under concurrency (no quota overrun from race conditions).

## 6. Non-functional requirements

| Area             | Requirement                                                                                                                              |
| ---------------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| Performance      | p95 time to first token ≤ 2 s (excluding tool/KB calls). p95 full response ≤ 15 s for typical prompts                                    |
| Availability     | Target 99.5% (single region, serverless)                                                                                                 |
| Scalability      | Handle at least 50 concurrent streaming sessions without errors (to be checked by F14)                                                   |
| Security         | Least-privilege IAM per Lambda. Secrets in Secrets Manager. Encryption at rest (DynamoDB, S3) and in transit. No PII in application logs |
| Cost             | Cost per request tracked. Free-tier cost per user per day is bounded by quota. Teardown possible with `terraform destroy`                |
| IaC              | All infrastructure in Terraform modules. No manual console changes                                                                       |
| Data correctness | Quota counters updated atomically (DynamoDB conditional/atomic updates)                                                                  |

## 7. Proposed architecture (high level)

```
Client (web UI / Postman)
   │  JWT
   ▼
Cognito ──► API Gateway (Cognito authorizer, usage plans)
               │
               ▼
          Lambda: chat handler ──► DynamoDB (sessions, messages, quota counters)
               │
               ├──► Bedrock ConverseStream (+ Guardrail)
               ├──► Bedrock Knowledge Bases (runbooks, reference) ◄── S3 docs
               └──► web_search tool ──► external search API (key in Secrets Manager)
               │
               ▼
          CloudWatch (logs, metrics, dashboard, alarms)
```

The streaming transport (API Gateway response streaming vs Lambda Function URL vs WebSocket API) is an open decision. See section 10.

## 8. Milestones

| Milestone                | Scope                                                                                                                               |
| ------------------------ | ----------------------------------------------------------------------------------------------------------------------------------- |
| M1: MVP                  | F1, F2 (Free/Premium quotas), F3 General role, F8 streaming, F9 history, F11 guardrail, F12 basic dashboard, F13 Terraform pipeline |
| M2: DevOps assistant     | F4 DevOps role, F5/F6 KBs with citations, F7 demo prompts, F10 web search                                                           |
| M3: Production readiness | F12 alarms/invocation logging, F13 config-driven model/prompt/KB/guardrail delivery plus evaluation gate, F14 load testing          |

## 9. Success metrics

- All P0 requirements pass automated tests on every deploy.
- Zero quota bypasses in load tests (tokens/requests never go past the tier limit by more than one in-flight request).
- p95 time to first token ≤ 2 s at the target concurrency.
- Prompt/model/guardrail/KB change goes from PR to deployed with no console steps.
- KB-grounded DevOps answers include a citation in ≥ 90% of golden-set cases.

## 10. Open questions

1. **Quota window:** daily reset (UTC), rolling 24 h, or monthly? This draft assumes daily UTC.
2. **Premium limits:** what are the actual numbers? Is there a hard cap or only rate limiting?
3. **How users become Premium:** admin-assigned Cognito group (assumed), or self-service later?
4. **Streaming transport:** API Gateway REST response streaming, Lambda Function URL with response streaming, or API Gateway WebSocket. Check current service support and auth fit before deciding.
5. **Front end:** build a web UI (e.g. static site on S3/CloudFront or Amplify), or is API + Postman enough for v1?
6. **Models:** which Bedrock model(s) per role? Should Free use a cheaper model than Premium?
7. **Web search provider:** Tavily, Brave, or something else? What does it cost per call?
8. **Reference KB contents:** which docs go in, and who curates them?
9. **History retention:** how long do conversations persist (e.g. 30/90 days)?
10. **Environments:** single `demo` environment or `dev` + `prod`?

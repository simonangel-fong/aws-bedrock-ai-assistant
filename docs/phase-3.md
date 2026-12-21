# Phase 3 - DevOps assistant feature

---

## Goal

- DevOps backend: answer questions from runbooks, with citations
- UI: login and chat
- Terraform env: `terraform/envs/dev`
- Skip any ADR

**Done when:** a DevOps user signs in, asks a question and gets an answer that cites a runbook.

**Out of scope:** guardrail, cost tracking, patient data (later phases).

---

## Architecture

```
Browser ──► CloudFront ──► S3 (UI)
   ├──────► Cognito (login)
   └──────► API Gateway ──► Lambda ──► Knowledge Base (runbooks)
                               ├─────► Bedrock model
                               └─────► DynamoDB (chat history)
```

---

## Tasks

| #   | Task                  | Goal                                         | Status |
| --- | --------------------- | -------------------------------------------- | ------ |
| T1  | Create runbooks       | sample runbooks                              | Done   |
| T2  | Create knowledge base | runbooks searchable                          | Done   |
| T3  | Create chat backend   | Lambda: answers with citations, chat history |        |
| T4  | Create login          | Cognito user pool, `devops` group            |        |
| T5  | Create API            | chat API, signed-in DevOps users only        |        |
| T6  | Create UI             | login and chat pages                         |        |
| T7  | Extend CI/CD          | deploy backend, UI and runbooks to `dev`     |        |
| T8  | Test end to end       | feature works in `dev`                       |        |

---

## Create knowledge base


```sh
export AWS_REGION=ca-central-1
KB=$(terraform -chdir=terraform/envs/dev output -raw knowledge_base_id)
DS=$(terraform -chdir=terraform/envs/dev output -raw knowledge_base_data_source_id)

aws bedrock-agent start-ingestion-job --knowledge-base-id "$KB" --data-source-id "$DS"

# test query
aws bedrock-agent-runtime retrieve --knowledge-base-id "$KB" \
  --retrieval-query '{"text":"The portal returns 502 after a deploy"}' \
  --query 'retrievalResults[].[score, location.s3Location.uri]' --output text
```

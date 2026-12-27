# Phase 1 - DevOps assistant feature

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
| T3  | Create chat backend   | Lambda: answers with citations, chat history | Done   |
| T4  | Create login          | Cognito user pool, `devops` group            | Done   |
| T5  | Create API            | chat API, signed-in DevOps users only        | Done   |
| T6  | Create UI             | login and chat pages                         | Done   |
| T7  | Extend CI/CD          | deploy backend, UI and runbooks to `dev`     | Done   |
| T8  | Test end to end       | feature works in `dev`                       | Done   |

---

## Commands

```sh
export AWS_REGION=ca-central-1
export KNOWLEDGE_BASE_ID=$(terraform -chdir=terraform/envs/dev output -raw knowledge_base_id)
export CHAT_FUNCTION=$(terraform -chdir=terraform/envs/dev output -raw chat_function_name)
export CHAT_TABLE=$(terraform -chdir=terraform/envs/dev output -raw chat_table_name)
export API=$(terraform -chdir=terraform/envs/dev output -raw api_url)
export POOL=$(terraform -chdir=terraform/envs/dev output -raw user_pool_id)
export CLIENT=$(terraform -chdir=terraform/envs/dev output -raw web_client_id)
```

### Knowledge base

```sh
# index the runbooks (the pipeline does this after each deploy)
DS=$(terraform -chdir=terraform/envs/dev output -raw knowledge_base_data_source_id)
aws bedrock-agent start-ingestion-job --knowledge-base-id "$KNOWLEDGE_BASE_ID" --data-source-id "$DS"

# test query
aws bedrock-agent-runtime retrieve --knowledge-base-id "$KNOWLEDGE_BASE_ID" \
  --retrieval-query '{"text":"The portal returns 502 after a deploy"}' \
  --query 'retrievalResults[].[score, location.s3Location.uri]' --output text
```

### Chat backend

```sh
# one question, run locally
uv run tests/live/local_chat.py "the website is throwing bad gateway since we shipped"

# follow-up question, with chat history
uv run tests/live/local_chat.py --session demo "terraform is locked"
uv run tests/live/local_chat.py --session demo "who do I escalate to?"

# all test questions against dev
uv run tests/live/check_chat.py --out /tmp/answers.md
```

### Users

Password: 14 characters or more, with upper and lower case, a number and a symbol. The first sign-in asks for a new password and an authenticator app.

```sh
NAME=demo-devops
read -rsp "Temporary password: " TEMP_PASSWORD
aws cognito-idp admin-create-user --user-pool-id "$POOL" --username "$NAME" \
  --temporary-password "$TEMP_PASSWORD" --message-action SUPPRESS
aws cognito-idp admin-add-user-to-group --user-pool-id "$POOL" --username "$NAME" --group-name devops

# address of the assistant
terraform -chdir=terraform/envs/dev output -raw web_url
```

### API

```sh
# chat from the terminal, after the first sign-in in the UI
uv run tests/live/chat_api.py demo-devops

# without a token: 401
curl -s -w '\n%{http_code}\n' "$API/chat" -d '{"message": "hi"}'
```

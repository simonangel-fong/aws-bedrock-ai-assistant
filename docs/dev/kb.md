# Bedrock Knowledge Bases

[Back](../../README.md)

- [Bedrock Knowledge Bases](#bedrock-knowledge-bases)
  - [Knowledge Bases Design](#knowledge-bases-design)
  - [Injection](#injection)

---

## Knowledge Bases Design

- S3 vector:
  - vector bucket
  - vector index
    - data type: float32
    - dimension: 1024
    - Distance metric: cosine
- kb
  - type: vector
  - embedding data type:float32
  - dimension: 1024
- data source
  - prefix: runbooks/

---

## Injection

```sh
export AWS_REGION=ca-central-1
export KNOWLEDGE_BASE_ID=$(terraform -chdir=terraform/envs/dev output -raw knowledge_base_id)
DS=$(terraform -chdir=terraform/envs/dev output -raw knowledge_base_data_source_id)

# ingestion
aws bedrock-agent start-ingestion-job --knowledge-base-id "$KNOWLEDGE_BASE_ID" --data-source-id "$DS"

# test query
aws bedrock-agent-runtime retrieve  \
    --knowledge-base-id "$KNOWLEDGE_BASE_ID"    \
    --retrieval-query '{"text":"The portal returns 502 after a deploy"}'    \
    --query 'retrievalResults[].[score, location.s3Location.uri]'   \
    --output text

# 0.8581764400005341      s3://aws-bedrock-ai-assistant-dev-099139718958/runbooks/rb-001-alb-502-after-deploy.md
# 0.5799939036369324      s3://aws-bedrock-ai-assistant-dev-099139718958/runbooks/rb-008-acm-certificate-renewal.md
# 0.5762886703014374      s3://aws-bedrock-ai-assistant-dev-099139718958/runbooks/rb-009-rollback-dropped-column.md
# 0.575138509273529       s3://aws-bedrock-ai-assistant-dev-099139718958/runbooks/rb-005-pod-crashloop-exit-137.md
# 0.5739408135414124      s3://aws-bedrock-ai-assistant-dev-099139718958/runbooks/rb-006-postgres-too-many-connections.md
```

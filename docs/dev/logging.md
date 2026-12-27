# Monitoring - Log & Trace

[Back](../../README.md)

- [Monitoring - Log \& Trace](#monitoring---log--trace)
  - [Model invokation logging](#model-invokation-logging)
    - [Apply guardrail](#apply-guardrail)
  - [Log and Trace](#log-and-trace)

---

## Model invokation logging

- enable
- destination:
   - Log bucket: encrypted with the log key, no public access, HTTPS only, kept 60 days

- Test

```sh
# login and test question:
# An engineer named Alice tries to log in to a remote host named alice-server with her username and password. What is the Linux command?

BUCKET=$(terraform -chdir=terraform/envs/platform output -raw log_bucket_name)

# model calls in the last 5 log files (a file can hold only the embedding call)
for KEY in $(aws s3api list-objects-v2 --bucket "$BUCKET" --prefix bedrock/ \
  --query 'sort_by(Contents, &LastModified)[-5:].Key' --output text); do
  aws s3 cp "s3://$BUCKET/$KEY" - | gunzip
done | jq 'select(.operation == "Converse") | {timestamp, modelId, requestMetadata}'

# ...
# {
#   "timestamp": "2026-12-27T00:12:13Z",
#   "modelId": "ca.anthropic.claude-haiku-5-5",
#   "requestMetadata": {
#     "user_id": "3cdd9558-2021-70ca-1741-3841f4c2d498",
#     "session_id": "e2b59217-013f-44d6-bf1d-40445f32ec93",
#     "request_id": "3686999a-1596-4ac5-a518-a71883f57c64"
#   }
# }
# {
#   "timestamp": "2026-12-27T00:23:08Z",
#   "modelId": "ca.anthropic.claude-haiku-5-5",
#   "requestMetadata": {
#     "user_id": "2c6dc578-2091-70d6-25ab-3e1c3b6b22ef",
#     "session_id": "03fec4f4-5787-4268-ae6c-3af31091787f",
#     "request_id": "9ec7dfe9-b6d7-417f-92ea-049a018d36e4"
#   }
# }

# user, prompt and answer (prompt: matched runbooks, then the question)
for KEY in $(aws s3api list-objects-v2 --bucket "$BUCKET" --prefix bedrock/ \
  --query 'sort_by(Contents, &LastModified)[-5:].Key' --output text); do
  aws s3 cp "s3://$BUCKET/$KEY" - | gunzip
done | jq 'select(.operation == "Converse") | {
  user: .requestMetadata.user_id,
  prompt: .input.inputBodyJson.messages[-1].content[0].text,
  answer: [.output.outputBodyJson.output.message.content[] | .text // empty] | join("")
}'
```

---

### Apply guardrail

- Test in the UI:

```txt
Why does 'aws s3 ls' fail? My key is AKIAIOS, secret wJalrXUtnFEMI/K7MDENG

```

```sh
export AWS_REGION=ca-central-1
SINCE=$(date -u -d '-10 min' +%Y-%m-%dT%H:%M:%SZ)   # last 10 minutes

# confirm in Lambda log
aws logs filter-log-events  \
    --log-group-name /aws/lambda/aws-bedrock-ai-assistant-dev-chat  \
    --start-time "$(date -d "$SINCE" +%s)000" --filter-pattern '"input_blocked"'    \
    --query 'events[].message'  \
    --output text

# [INFO]  2026-12-27T01:21:30.624Z        8b2c320a-bef4-438e-a5b4-c5450914446a    {"request_id": "d4bdf691-bb5a-4b8e-95cf-7cde5b6c62a6", "source_ip": "99.242.65.224", "user_id": "3cdd9558-2021-70ca-1741-3841f4c2d498", "session_id": "ae967497-a6b9-44fb-98f2-00b0631d1415", "inputTokens": 0, "outputTokens": 0, "citations": [], "runbooks_found": null, "truncated": false, "guardrail": "input_blocked", "status": 200, "duration_ms": 962}

# confirm whether sensitive data is logged in log bucket
BUCKET_LOG=$(terraform -chdir=terraform/envs/platform output -raw log_bucket_name)

for KEY in $(aws s3api list-objects-v2 --bucket "$BUCKET_LOG" --prefix bedrock/ \
  --query "Contents[?LastModified>='$SINCE'].Key" --output text); do
  aws s3 cp "s3://$BUCKET/$KEY" - | gunzip
done | grep -c AKIAIOS
# 0
```

---

## Log and Trace

- API Gateway access log
  - 60 days, no request or response body
- Log groups (API, chat Lambda): encrypted with the log key
- X-Ray tracing: API stage and chat Lambda

- Test in the UI:

```txt
Why does 'aws s3 ls' fail? My key is AKIAIOS, secret wJalrXUtnFEMI/K7MDENG

```

```sh
export AWS_REGION=ca-central-1
SINCE=$(date -u -d '-10 min' +%Y-%m-%dT%H:%M:%SZ)

# API access log
aws logs filter-log-events  \
    --log-group-name /aws/apigateway/aws-bedrock-ai-assistant-dev-api   \
    --start-time "$(date -d "$SINCE" +%s)000"   \
    --query 'events[].message'  \
    --output text

# {"callerIp":"99.242.65.224","error":"-","httpMethod":"POST","integrationError":"-","integrationLatency":"1347","latencyMs":"1390","path":"/api/chat","requestId":"d4bdf691-bb5a-4b8e-95cf-7cde5b6c62a6","requestTime":"27/Dec/2026:01:21:29 +0000","status":"200","userId":"3cdd9558-2021-70ca-1741-3841f4c2d498"}

# traces: duration per request
aws xray get-trace-summaries    \
    --start-time "$(date -d "$SINCE" +%s)"      \
    --end-time "$(date +%s)"    \
    --query 'TraceSummaries[].[Id, Duration, ResponseTime]'     \
    --output text

# 1-6b3068f1-44ccf10f11db0b561d464e69     0.246   0.246
# 1-6b306819-368966464a25886f5e5cf960     1.391   1.391
# 1-6b3067b9-67736033782e086f032b436a     1.005   1.005
# 1-6b306843-117eed4544884d6204eb122a     0.277   0.277

# log groups use the log key
aws logs describe-log-groups        \
    --log-group-name-prefix /aws/   \
    --query "logGroups[?contains(logGroupName, 'aws-bedrock-ai-assistant-dev')].[logGroupName, kmsKeyId]"   \
    --output text

# /aws/apigateway/aws-bedrock-ai-assistant-dev-api        arn:aws:kms:ca-central-1:099139718958:key/748c0efa-6d45-4c3f-b070-a26979e722d1
# /aws/lambda/aws-bedrock-ai-assistant-dev-chat   arn:aws:kms:ca-central-1:099139718958:key/748c0efa-6d45-4c3f-b070-a26979e722d1

```

# Phase 6 - Audit access
- [Phase 6 - Audit access](#phase-6---audit-access)
  - [Goal](#goal)
  - [Tasks](#tasks)
  - [Audit sources](#audit-sources)
  - [Activity trail](#activity-trail)
  - [Chat log gaps](#chat-log-gaps)
  - [Audit queries](#audit-queries)
  - [Decisions](#decisions)

---

## Goal

- audit role: read-only, for the audit team
- activity trail: who did what, when, under what condition

**Done when:** an auditor signs in with the audit role, traces a chat from user to answer and an AWS change to the person or role that made it, and can't change or delete anything.

---

## Tasks

| #   | Task                  | Goal                                                               | Status |
| --- | --------------------- | ------------------------------------------------------------------ | ------ |
| T1  | Create activity trail | AWS changes and log bucket access recorded in the log bucket       |        |
| T2  | Close chat log gaps   | user's IP logged; chat data kept 60 days; chat table access logged |        |
| T3  | Create audit queries  | saved queries: activity by user, one request, blocked, AWS changes |        |
| T4  | Create audit role     | read logs, run the saved queries, look up a user; nothing else     |        |
| T5  | Test audit access     | both traces work; write, delete and other data are denied          |        |

---

## Audit sources

| Question        | Chat                                               | AWS account               |
| --------------- | -------------------------------------------------- | ------------------------- |
| Who             | user ID, matched to the email in Cognito           | IAM user or role          |
| What            | question and answer (invocation log)               | API call and resource     |
| When            | request time (API log)                             | event time                |
| Which condition | model, guardrail result, runbooks cited, source IP | source IP, result, errors |

- Chat logs are joined by `request_id`
- Blocked questions: who, when and the result only, the text is never logged

---

## Activity trail

- One CloudTrail trail, all regions, managed in `platform`; logs stay in `ca-central-1`
- Stored in the log bucket under `cloudtrail/`, encrypted with the log key
- Kept 1 year; chat logs stay at 60 days

| Events             | Recorded                                       | Cost                 |
| ------------------ | ---------------------------------------------- | -------------------- |
| Account activity   | sign-ins, roles assumed, AWS changes and reads | free (first copy)    |
| Log bucket objects | read and delete, not upload                    | USD 0.10 per 100,000 |

- Uploads left out: each trail delivery would record itself
- Covers the whole account, not only this project: queries filter by project (T3)

- Test

```sh
export AWS_REGION=ca-central-1

# 1. create the trail (admin, local)
terraform -chdir=terraform/envs/platform apply

TRAIL=$(terraform -chdir=terraform/envs/platform output -raw audit_trail_arn)
BUCKET=$(terraform -chdir=terraform/envs/platform output -raw log_bucket_name)
SINCE=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# 2. logging: True, no delivery error
aws cloudtrail get-trail-status     \
    --name "$TRAIL"     \
    --query '[IsLogging, LatestDeliveryError, LatestDigestDeliveryError]'   \
    --output text

# True    None    None

# 3. read one chat log file, and ask a question in the UI
KEY=$(aws s3api list-objects-v2 --bucket "$BUCKET" --prefix bedrock/ \
  --query 'sort_by(Contents, &LastModified)[-1].Key' --output text)

aws s3 cp "s3://$BUCKET/$KEY" - > /dev/null

# 4. about 15 minutes later: who, what, when, source IP
for FILE in $(aws s3api list-objects-v2 --bucket "$BUCKET" \
  --prefix "cloudtrail/AWSLogs/$(aws sts get-caller-identity --query Account --output text)/CloudTrail/$AWS_REGION/" \
  --query "Contents[?LastModified>='$SINCE'].Key" --output text); do
  aws s3 cp "s3://$BUCKET/$FILE" - | gunzip
done | jq -c '.Records[] | select(.eventName == "GetObject" or .eventName == "PutBucketPolicy")
  | [.userIdentity.arn, .eventName, .requestParameters.key, .eventTime, .sourceIPAddress]'

# ["arn:aws:iam::099139718958:user/wenhaofang","GetObject","cloudtrail/AWSLogs/099139718958/CloudTrail/ca-central-1/2026/12/23/099139718958_CloudTrail_ca-central-1_20261223T0150Z_eNQvy8BvHUQ1FOWx.json.gz","2026-12-23T02:04:03Z","99.242.65.224"]
# ["arn:aws:iam::099139718958:user/wenhaofang","GetObject","cloudtrail/AWSLogs/099139718958/CloudTrail/ca-central-1/2026/12/23/099139718958_CloudTrail_ca-central-1_20261223T0155Z_pDh0iGX8M1vIpZMs.json.gz","2026-12-23T02:04:04Z","99.242.65.224"]
# ["arn:aws:iam::099139718958:user/wenhaofang","GetObject","cloudtrail/AWSLogs/099139718958/CloudTrail/ca-central-1/2026/12/23/099139718958_CloudTrail_ca-central-1_20261223T0205Z_nUqkvWiIS2Lg8mnS.json.gz","2026-12-23T02:04:07Z","99.242.65.224"]

# 5. Bedrock logs still arrive: a file newer than the test
aws s3api list-objects-v2   \
    --bucket "$BUCKET"  \
    --prefix bedrock/   \
    --query "Contents[?LastModified>='$SINCE'].Key" \
    --output text

# bedrock/AWSLogs/099139718958/BedrockModelInvocationLogs/ca-central-1/2026/12/23/03/20261223T032011444Z_c4574356f8414c87.json.gz bedrock/AWSLogs/099139718958/BedrockModelInvocationLogs/ca-central-1/2026/12/23/03/20261223T032016587Z_15e5d33a214765b0.json.gz

# 6. a few hours later: log files are valid
aws cloudtrail validate-logs    \
    --trail-arn "$TRAIL"    \
    --start-time "$SINCE"

# Validating log files for trail arn:aws:cloudtrail:ca-central-1:099139718958:trail/aws-bedrock-ai-assistant-audit between 2026-12-23T01:33:55Z and 2026-12-23T02:54:01Z

# Results requested for 2026-12-23T01:33:55Z to 2026-12-23T02:54:01Z
# Results found for 2026-12-23T01:33:55Z to 2026-12-23T02:08:38Z:

# 1/1 digest files valid
# 22/22 log files valid
```

---

## Chat log gaps

| Gap                             | Change                                                            | Where      |
| ------------------------------- | ----------------------------------------------------------------- | ---------- |
| User's IP not logged            | user's IP in the API log and the chat Lambda log                  | `dev`      |
| Chat Lambda log kept 30 days    | 60 days, like the other chat logs                                 | `dev`      |
| Chat history kept 90 days       | 60 days, for new chats                                            | `dev`      |
| Chat table access not recorded  | trail records every read and write on the table                   | `platform` |
| Chat log overwrite not recorded | trail records uploads under `bedrock/` (no loop: not trail files) | `platform` |

- User's IP: the address API Gateway sees, a forged `X-Forwarded-For` is ignored
  - tested: same IP through the UI and straight to the API, so it doesn't show whether the UI was bypassed
  - requests rejected before the Lambda (401): in the API log only
- Table events hold the user ID and session ID, not the question or answer

- Test

```sh
export AWS_REGION=ca-central-1
SINCE=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# 1. trail: chat log uploads and chat table (admin, local)
terraform -chdir=terraform/envs/platform apply

# 2. IP in both logs, 60 days
terraform -chdir=terraform/envs/dev apply

# 3. in the UI, ask: The portal returns 502 after a deploy. What do I check?

# user's IP: same as my own IP
curl -s https://checkip.amazonaws.com

aws logs filter-log-events  \
    --log-group-name /aws/lambda/aws-bedrock-ai-assistant-dev-chat \
    --start-time "$(date -d "$SINCE" +%s)000" --filter-pattern '"source_ip"'    \
    --query 'events[].message'  \
    --output text

# [INFO]  2026-12-23T03:19:21.616Z        379afad7-73e6-4a37-8600-383bfcfb3873    {"request_id": "4b19473d-795f-42d4-a73c-c679a7dd61a5", "source_ip": "99.242.65.224", "user_id": "ac9d8578-00f1-7080-6d54-b64ec0ac1a53", "session_id": "708d562a-95d0-4007-9e1f-b499445a729d", "inputTokens": 970, "outputTokens": 653, "citations": ["RB-001"], "runbooks_found": 1, "truncated": false, "guardrail": null, "status": 200, "duration_ms": 4719}

# same request ID, same IP
aws logs filter-log-events  \
    --log-group-name /aws/apigateway/aws-bedrock-ai-assistant-dev-api   \
    --start-time "$(date -d "$SINCE" +%s)000"   \
    --query 'events[].message'  \
    --output text

# {"callerIp":"99.242.65.224","error":"-","httpMethod":"POST","integrationError":"-","integrationLatency":"5089","latencyMs":"5093","path":"/api/chat","requestId":"4b19473d-795f-42d4-a73c-c679a7dd61a5","requestTime":"23/Dec/2026:03:19:16 +0000","status":"200","userId":"ac9d8578-00f1-7080-6d54-b64ec0ac1a53"}

# a new Bedrock log file, a few minutes later
BUCKET=$(terraform -chdir=terraform/envs/platform output -raw log_bucket_name)

aws s3api list-objects-v2   \
    --bucket "$BUCKET"  \
    --prefix bedrock/   \
    --query "Contents[?LastModified>='$SINCE'].Key" \
    --output text

# bedrock/AWSLogs/099139718958/BedrockModelInvocationLogs/ca-central-1/2026/12/23/03/20261223T032011444Z_c4574356f8414c87.json.gz bedrock/AWSLogs/099139718958/BedrockModelInvocationLogs/ca-central-1/2026/12/23/03/20261223T032016587Z_15e5d33a214765b0.json.gz

# 4. forged IP: refused (401), the API log shows my own IP, not 1.2.3.4
curl -s -X POST "$(terraform -chdir=terraform/envs/dev output -raw web_url)api/chat" \
  -H "X-Forwarded-For: 1.2.3.4" -d '{"message": ""}'

# {"callerIp":"99.242.65.224","error":"Unauthorized", ... "path":"/api/chat","requestTime":"23/Dec/2026:03:27:08 +0000","status":"401","userId":"-"}

# 5. read the chat table, then find it in the trail about 15 minutes later
aws dynamodb scan   \
    --table-name aws-bedrock-ai-assistant-dev-chat  \
    --select COUNT  \
    --query Count

# 13

for FILE in $(aws s3api list-objects-v2 --bucket "$BUCKET" \
  --prefix "cloudtrail/AWSLogs/$(aws sts get-caller-identity --query Account --output text)/CloudTrail/$AWS_REGION/" \
  --query "Contents[?LastModified>='$SINCE'].Key" --output text); do
  aws s3 cp "s3://$BUCKET/$FILE" - | gunzip
done | jq -c '.Records[]
  | select((.eventSource == "dynamodb.amazonaws.com" and .eventCategory == "Data")
    or (.eventName == "PutObject" and ((.requestParameters.key // "") | startswith("bedrock/"))))
  | [.userIdentity.arn // .userIdentity.invokedBy, .eventName, .eventTime, .sourceIPAddress]'

# ["bedrock.amazonaws.com","PutObject","2026-12-23T03:20:11Z","bedrock.amazonaws.com"]
```

---

## Audit queries

| Query             | Answers                                                             | Source         | Tool          |
| ----------------- | ------------------------------------------------------------------- | -------------- | ------------- |
| Activity by user  | requests per user: when, from which IP, status                      | API log        | Logs Insights |
| One request       | user, IP, guardrail result, runbooks cited, status, by `request_id` | API and Lambda | Logs Insights |
| Blocked, refused  | who was blocked by the guardrail or refused (401, 403), and when    | API and Lambda | Logs Insights |
| Conversation      | question, answer and model, by request, session or user             | Bedrock log    | Athena        |
| AWS changes       | who changed what, when, from which IP, success or error             | trail          | Athena        |
| Chat data access  | who read, overwrote or deleted chat logs or the chat table          | trail          | Athena        |

- Athena: two tables on the log bucket, `chats` and `activity`, by date, new files found automatically
  - `activity` covers every enabled region
  - own workgroup: 1 GB limit per query, so a query costs USD 0.005 at most
  - results kept by Athena for 24 hours, encrypted with the log key: auditors need no write access to a bucket
- AWS changes: the whole account, with a column for this project's name; resources known only by ID (key, API) don't match the name
- Users appear by ID, the email lookup comes with the audit role (T4)
- All times in UTC

- Steps
  1. `platform`: Athena tables, workgroup and 3 saved queries; log key allows Athena results
  2. `dev`: 3 saved Logs Insights queries, next to their log groups
  3. CI roles: read access to the new resources, dev role can't change the audit ones
  4. Apply (`platform` local, `dev` as usual), then test

- Test
  - one real question found by all of: user, `request_id`, conversation; same user and time in each
  - a blocked question: listed, without its text
  - the trail change made in T2: listed under AWS changes, with my identity
  - my scan of the chat table: listed under chat data access, the app's own use left out

---

## Decisions

| Topic            | Proposal                                                                         |
| ---------------- | -------------------------------------------------------------------------------- |
| Trail            | CloudTrail, one trail in `platform`; the first copy of management events is free |
| Queries          | Athena for S3 logs, Logs Insights for the API and Lambda logs; pay per query     |
| Chat text        | auditors can read it; each read of the log bucket is recorded                    |
| Tamper detection | CloudTrail log file validation                                                   |
| Retention        | trail: 1 year; chat logs and history: 60 days                                    |
| Sign-in          | to confirm: who can assume the audit role, MFA required                          |

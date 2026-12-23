# Phase 6 - Audit access
- [Phase 6 - Audit access](#phase-6---audit-access)
  - [Goal](#goal)
  - [Tasks](#tasks)
  - [Audit sources](#audit-sources)
  - [Activity trail](#activity-trail)
  - [Chat log gaps](#chat-log-gaps)
  - [Audit queries](#audit-queries)
  - [Decisions](#decisions)
  - [Production design: IAM](#production-design-iam)

---

## Goal

- activity trail: who did what, when, under what condition
- audit queries: answers from the trail and the chat logs
- audit access for the audit team: production design only, not built

**Done when:** the saved queries trace a chat from user to answer, and an AWS change to the person or role that made it.

---

## Tasks

| #   | Task                  | Goal                                                               | Status |
| --- | --------------------- | ------------------------------------------------------------------ | ------ |
| T1  | Create activity trail | AWS changes and log bucket access recorded in the log bucket       | Done   |
| T2  | Close chat log gaps   | user's IP logged; chat data kept 60 days; chat table access logged | Done   |
| T3  | Create audit queries  | saved queries: activity by user, one request, blocked, AWS changes | Done   |
| T4  | Design audit access   | production IAM design for the audit team, not built                | Done   |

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

| Query              | Answers                                                             | Source         | Tool          |
| ------------------ | ------------------------------------------------------------------- | -------------- | ------------- |
| `activity-by-user` | requests per user: first, last, from which IP, status               | API log        | Logs Insights |
| `one-request`      | user, IP, guardrail result, runbooks cited, status, by `request_id` | API and Lambda | Logs Insights |
| `blocked-refused`  | who was blocked by the guardrail or refused (401, 403), and when    | API and Lambda | Logs Insights |
| `conversation`     | question, answer and model, by request, session or user ID          | Bedrock log    | Athena        |
| `aws-changes`      | who changed what, when, from which IP, success or error             | trail          | Athena        |
| `chat-data-access` | who read, overwrote or deleted chat logs or the chat table          | trail          | Athena        |

- Athena: two tables on the log bucket, `chats` and `activity`, by date, new files found automatically
  - `activity` covers every enabled region
  - own workgroup: 10 GB limit per query (about a year of the trail), so a query costs USD 0.05 at most
  - results kept by Athena for 24 hours, encrypted with the log key: no write access to a bucket needed
- `conversation`
  - the answer is the model's, before the guardrail: masked emails and blocked answers are readable
  - the question is cut from the prompt; `question_with_runbooks` is the full text sent to the model
- `aws-changes`: the whole account, `names_this_project` marks this project; resources known only by ID (key, API) aren't marked
- Users appear by ID; name and email are in the Cognito user pool
- All times in UTC

- Where to run them
  - Logs Insights: CloudWatch > Logs Insights > saved queries > `aws-bedrock-ai-assistant-audit`; set the dates at the top
  - Athena: workgroup `aws-bedrock-ai-assistant-audit` > Saved queries; enter the days as `'2026/12/22'`, with quotes

- Test

```sh
export AWS_REGION=ca-central-1

# 1. tables, Athena queries (admin, local)
terraform -chdir=terraform/envs/platform apply

# 2. Logs Insights queries
terraform -chdir=terraform/envs/dev apply

# run a saved Athena query: audit <name> <parameters>
WORKGROUP=aws-bedrock-ai-assistant-audit
audit() {
  local NAME=$1 ID SQL RUN STATE=QUEUED
  shift
  for ID in $(aws athena list-named-queries --work-group "$WORKGROUP" --query 'NamedQueryIds[]' --output text); do
    SQL=$(aws athena get-named-query --named-query-id "$ID" --output json |
      jq -r --arg name "audit-$NAME" '.NamedQuery | select(.Name == $name) | .QueryString')
    [ -n "$SQL" ] && break
  done
  RUN=$(aws athena start-query-execution --work-group "$WORKGROUP" --query-string "$SQL" \
    --query-execution-context Database=aws_bedrock_ai_assistant_audit \
    --execution-parameters "$@" --query QueryExecutionId --output text) || return
  while [ "$STATE" = QUEUED ] || [ "$STATE" = RUNNING ]; do
    sleep 2
    STATE=$(aws athena get-query-execution --query-execution-id "$RUN" \
      --query QueryExecution.Status.State --output text)
  done
  aws athena get-query-execution --query-execution-id "$RUN" --output text \
    --query 'QueryExecution.[Status.State, Status.StateChangeReason, Statistics.DataScannedInBytes]'
  aws athena get-query-results --query-execution-id "$RUN" --max-items 20 --output json |
    jq -c '.ResultSet.Rows[].Data | map(.VarCharValue)'
}

# 3. question and answer of the request tested in T2
audit conversation "'2026/12/23'" "'2026/12/23'" "'4b19473d-795f-42d4-a73c-c679a7dd61a5'"
# SUCCEEDED       None    4208
# ["time","user_id","session_id","request_id","model","question","answer","question_with_runbooks"]
# ["2026-12-23T03:19:18Z","ac9d8578-00f1-7080-6d54-b64ec0ac1a53","708d562a-95d0-4007-9e1f-b499445a729d","4b19473d-795f-42d4-a73c-c679a7dd61a5","ca.anthropic.claude-haiku-5-5","The portal returns 502 after a deploy. What do I check?","**Most likely cause:** the new release is failing target health checks. Common reasons are a crash on startup, the app listening on a different port than 8080, or a security group change blocking the load balancer.\n\nIf users are affected, treat this as SEV-1. [RB-001]\n\n**Check, in this order:** [RB-001]\n\n1. **Target group health:** find the unhealthy targets and their reason codes.\n2. **`portal-web` logs since the deploy:** look for crashes and startup errors.\n3. **Port:** confirm the app listens on 8080, the port the target group uses.\n4. **Security group:** confirm the app security group allows 8080 from the load balancer security group.\n5. **Release diff:** compare the image, config and environment variables with the previous release.\n6. **Intermittent 502s only:** confirm the app keep-alive timeout (75 s) is longer than the load balancer idle timeout (60 s).\n\n**If users are affected and the deploy is the likely cause, roll back first and investigate afterwards.** Then confirm all targets are healthy and the 5XX count returns to zero. [RB-001]\n\nIf the release included a database migration, the runbook says to read RB-009 before rolling back. I don't have RB-009, so check it yourself before you roll back.\n\n**Escalate to Platform on-call if the issue isn't resolved within 15 minutes.** [RB-001]","<runbook id=\"RB-001\">\n# RB-001: Load balancer returns 502 after a deploy\n\n- Service: patient portal (`portal-web`), behind an Application Load Balancer\n- Severity: SEV-1 if users are affected\n- Escalate to: Platform on-call, after 15 minutes\n\n## Symptoms\n\n- Users see `502 Bad Gateway`\n- The `HTTPCode_ELB_5XX_Count` metric rises soon after a deploy\n\n## Diagnose\n\n1. Check the target group health and the reason code of unhealthy targets.\n2. Read the `portal-web` logs since the deploy. Look for crashes and startup errors.\n3. Confirm that the app listens on port 8080, the port used by the target group.\n4. Confirm that the app security group allows port 8080 from the load balancer security group.\n5. Compare the release with the previous one: image, configuration, environment variables.\n6. If the 502s are intermittent, check that the app keep-alive timeout (75 s) is longer than the load balancer idle timeout (60 s).\n\n## Fix\n\n- Users affected and the deploy is the likely cause: roll back first, investigate afterwards. If the release included a database migration, read RB-009 before rolling back.\n- Otherwise, correct the port, security group or configuration, then redeploy.\n- Confirm that all targets are healthy and the 502 count returns to zero.\n\n## Prevent\n\n- Test the health check path `/healthz` in staging before each release.\n- Enable automatic rollback when targets fail their health checks.\n</runbook>\n\nThe portal returns 502 after a deploy. What do I check?"]

# 4. my own changes
audit aws-changes "'2026/12/23'" "'2026/12/23'"

# 5. my reads of the chat logs and scan of the chat table; the app is not listed
audit chat-data-access "'2026/12/23'" "'2026/12/23'"

# 6. in the Logs Insights console: the same request ID in one-request,
#    a blocked question in blocked-refused, without its text
```

---

## Decisions

| Topic            | Proposal                                                                         |
| ---------------- | -------------------------------------------------------------------------------- |
| Trail            | CloudTrail, one trail in `platform`; the first copy of management events is free |
| Queries          | Athena for S3 logs, Logs Insights for the API and Lambda logs; pay per query     |
| Chat text        | auditors can read it; each read of the log bucket is recorded                    |
| Tamper detection | CloudTrail log file validation                                                   |
| Retention        | trail: 1 year; chat logs and history: 60 days                                    |
| Audit role       | not built: the admin runs the queries in dev; production design below            |

---

## Production design: IAM

- Not built, design only

- Sign-in: IAM Identity Center, no IAM users or access keys
  - `audit` group from the company directory; joiners and leavers handled there
  - MFA required, sessions of 1 hour
  - each auditor signs in under their own name, so the trail shows who read what
- Access: one permission set, `audit-read-only`, assigned to the `audit` group

| Can                | Scope                                                        | Why                                    |
| ------------------ | ------------------------------------------------------------ | -------------------------------------- |
| Run Athena queries | audit workgroup and its two tables                           | conversation, AWS changes, data access |
| Run Logs Insights  | API and chat Lambda log groups                               | activity, one request, blocked         |
| Read log files     | log bucket; log key: decrypt, and encrypt for Athena results | needed by Athena and log validation    |
| Look up a user     | list users in this project's Cognito user pool               | user ID to name and email              |
| Check the trail    | trail status, settings and public keys                       | trail is on, log files are valid       |

- Not allowed, by leaving it out:
  - change or delete logs, tables, saved queries, the trail or users
  - read the chat table, the runbook files or other projects' data
  - use the assistant
- Separation of duties
  - trail and log bucket in a separate log account, the admin of the assistant has no write access there
  - S3 Object Lock on the logs: nobody can delete them before the retention ends
  - organization policy (SCP): nobody can stop the trail or model logging
  - access to the audit group reviewed every quarter
- Accepted: auditors see model answers before the guardrail, including masked emails; each read is recorded
- Before go-live: test with a real auditor sign-in that the queries work and that write, delete and other data are denied

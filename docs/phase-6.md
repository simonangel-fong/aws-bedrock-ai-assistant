# Phase 6 - Audit access
- [Phase 6 - Audit access](#phase-6---audit-access)
  - [Goal](#goal)
  - [Tasks](#tasks)
  - [Audit sources](#audit-sources)
  - [Activity trail](#activity-trail)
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
| T2  | Close chat log gaps   | source IP in the API log; same retention for all logs              |        |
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

## Decisions

| Topic            | Proposal                                                                         |
| ---------------- | -------------------------------------------------------------------------------- |
| Trail            | CloudTrail, one trail in `platform`; the first copy of management events is free |
| Queries          | Athena for S3 logs, Logs Insights for the API and Lambda logs; pay per query     |
| Chat text        | auditors can read it; each read of the log bucket is recorded                    |
| Tamper detection | CloudTrail log file validation                                                   |
| Retention        | trail: 1 year; chat logs: 60 days (chat Lambda log: 30 now, T2)                  |
| Sign-in          | to confirm: who can assume the audit role, MFA required                          |

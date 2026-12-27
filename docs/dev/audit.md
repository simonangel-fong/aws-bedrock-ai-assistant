# Monitoring - Audit

[Back](../../README.md)

- [Monitoring - Audit](#monitoring---audit)
  - [Activity trail](#activity-trail)

---

## Activity trail

- Stored in the log bucket under `cloudtrail/`, encrypted with the log key
- Kept 1 year; chat logs stay at 60 days

| Events             | Recorded                                       | Cost                 |
| ------------------ | ---------------------------------------------- | -------------------- |
| Account activity   | sign-ins, roles assumed, AWS changes and reads | free (first copy)    |
| Log bucket objects | read and delete, not upload                    | USD 0.10 per 100,000 |

- Test in the UI:

```txt
Why does 'aws s3 ls' fail? My key is AKIAIOS, secret wJalrXUtnFEMI/K7MDENG

```

```sh
export AWS_REGION=ca-central-1

TRAIL=$(terraform -chdir=terraform/envs/platform output -raw audit_trail_arn)
BUCKET=$(terraform -chdir=terraform/envs/platform output -raw log_bucket_name)
SINCE=$(date -u -d '-10 min' +%Y-%m-%dT%H:%M:%SZ)

# logging: True, no delivery error
aws cloudtrail get-trail-status     \
    --name "$TRAIL"     \
    --query '[IsLogging, LatestDeliveryError, LatestDigestDeliveryError]'   \
    --output text

# True    None    None

# 3. read one chat log file, and ask a question in the UI
KEY=$(aws s3api list-objects-v2 --bucket "$BUCKET" --prefix bedrock/ \
  --query 'sort_by(Contents, &LastModified)[-1].Key' --output text)

# list records: who, what, when, source IP
for FILE in $(aws s3api list-objects-v2 --bucket "$BUCKET" \
  --prefix "cloudtrail/AWSLogs/$(aws sts get-caller-identity --query Account --output text)/CloudTrail/$AWS_REGION/" \
  --query "Contents[?LastModified>='$SINCE'].Key" --output text); do
  aws s3 cp "s3://$BUCKET/$FILE" - | gunzip
done | jq -c '.Records[] | select(.eventName == "GetObject" or .eventName == "PutBucketPolicy")
  | [.userIdentity.arn, .eventName, .requestParameters.key, .eventTime, .sourceIPAddress]'

# Bedrock logs still arrive: a file newer than the test
aws s3api list-objects-v2   \
    --bucket "$BUCKET"  \
    --prefix bedrock/   \
    --query "Contents[?LastModified>='$SINCE'].Key" \
    --output text

# a few hours later: log files are valid
aws cloudtrail validate-logs    \
    --trail-arn "$TRAIL"    \
    --start-time "$SINCE"
```

---

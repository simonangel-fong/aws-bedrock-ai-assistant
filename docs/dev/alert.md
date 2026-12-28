# Monitoring - Alert

[Back](../../README.md)

- [Monitoring - Alert](#monitoring---alert)
  - [Alerts](#alerts)

---


## Alerts

- One SNS topic, emails the admin
  - managed in `platform`, encrypted with the log key
  - email subscribed by hand: the repo is public

| Alert           | Fires when                                           |
| --------------- | ---------------------------------------------------- |
| Server errors   | 2 or more 5XX in 15 minutes                          |
| Slow answers    | p95 latency above 15 s for 15 minutes                |
| Chats not saved | any history save failure                             |
| Model cost      | estimated chat model cost above USD 1 in a day       |
| Project budget  | USD 10 a month: 80% and 100% spent, or 100% forecast |

- No alert: 4XX and blocked questions (normal use), Lambda errors (counted as 5XX)

```sh
export AWS_REGION=ca-central-1

# 1. topic and budget (admin, local)
terraform -chdir=terraform/envs/platform apply

# 2. subscribe, then click the link in the email
aws sns subscribe --protocol email --notification-endpoint "<admin-email>" \
  --topic-arn "$(terraform -chdir=terraform/envs/platform output -raw alert_topic_arn)"

# 3. alarms
terraform -chdir=terraform/envs/dev apply

# 4. test: an email arrives, then the alarm returns to OK by itself
aws cloudwatch set-alarm-state  \
    --alarm-name aws-bedrock-ai-assistant-dev-server-errors     \
    --state-value ALARM     \
    --state-reason "Test"
```

![sns_email](../images/sns_email.png)

---

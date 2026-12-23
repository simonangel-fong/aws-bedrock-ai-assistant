# Phase 5 -  Admin: metrics & cost
- [Phase 5 -  Admin: metrics \& cost](#phase-5----admin-metrics--cost)
  - [Goal](#goal)
  - [Tasks](#tasks)
  - [App metrics](#app-metrics)
  - [Metrics dashboard](#metrics-dashboard)
  - [Cost tracking](#cost-tracking)
  - [Cost dashboard](#cost-dashboard)
  - [Alerts](#alerts)
  - [Monthly report](#monthly-report)
  - [Decisions](#decisions)

---

## Goal

- app metrics: usage, latency, errors, tokens, blocked requests
- cost monitoring: cost by service, monthly report

**Done when:** the admin sees app metrics and cost on dashboards, gets an alert when something is wrong, and receives a monthly cost report by email.

---

## Tasks

| #   | Task                     | Goal                                                   | Status |
| --- | ------------------------ | ------------------------------------------------------ | ------ |
| T1  | Publish app metrics      | requests, latency, errors, tokens, blocked requests    | Done   |
| T2  | Create metrics dashboard | app, API and model metrics on one page                 | Done   |
| T3  | Enable cost tracking     | project cost separated by tag, model cost included     | Done   |
| T4  | Create cost dashboard    | cost by service, daily and month to date               | Done   |
| T5  | Create alerts            | email on errors, high latency and budget overrun       | Done   |
| T6  | Create monthly report    | last month's cost by service, change from month before | Done   |

---

## App metrics

- Namespace `DevOpsAssistant`, dimension `FunctionName`

- built in metrics

| Group     | Metrics                                                      |
| --------- | ------------------------------------------------------------ |
| API       | requests, 4XX, 5XX, latency p50/p95                          |
| Lambda    | errors, throttles, duration p95, concurrency                 |
| Model     | invocations, latency, errors, throttles, input/output tokens |
| Guardrail | calls, interventions, latency, text units                    |

- Cusomized metrics
  - answers with/without citation, no runbook found, input blocked, output blocked, output masked, truncated answers, history save failures
  - - Each metric is 0 or 1, so its average is a rate
  - Failed requests publish nothing, the API metrics count them

| Metric              | Counts when                               |
| ------------------- | ----------------------------------------- |
| `CitedAnswers`      | the answer cites a runbook                |
| `UncitedAnswers`    | the answer cites none                     |
| `NoRunbookFound`    | no matching runbook (part of uncited)     |
| `InputBlocked`      | the guardrail blocks the question         |
| `OutputBlocked`     | the guardrail blocks the answer           |
| `OutputMasked`      | an email or phone is masked in the answer |
| `TruncatedAnswers`  | the answer hits the token limit           |
| `HistorySaveErrors` | the chat is not saved                     |

---

- Test in the UI:
  - `The portal returns 502 after a deploy. What do I check?`
  - `How do I list files by size in Linux?`
  - `Why does 'aws s3 ls' fail? My key is AKIAIOS, secret wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY`

```sh
export AWS_REGION=ca-central-1
FUNCTION=aws-bedrock-ai-assistant-dev-chat

# list 8 metrics
aws cloudwatch list-metrics --namespace DevOpsAssistant \
  --query 'Metrics[].MetricName' --output text

# UncitedAnswers  NoRunbookFound  HistorySaveErrors       InputBlocked    OutputBlocked   TruncatedAnswers        OutputMasked    CitedAnswers

# count in the last hour
for METRIC in CitedAnswers UncitedAnswers NoRunbookFound InputBlocked; do
  echo "$METRIC: $(aws cloudwatch get-metric-statistics --namespace DevOpsAssistant \
    --metric-name "$METRIC" --dimensions Name=FunctionName,Value="$FUNCTION" \
    --start-time "$(date -u -d '-1 hour' +%Y-%m-%dT%H:%M:%SZ)" --end-time "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --period 3600 --statistics Sum --query 'sum(Datapoints[].Sum)' --output text)"
done

# CitedAnswers: 1.0
# UncitedAnswers: 1.0
# NoRunbookFound: 0.0
# InputBlocked: 1.0

```

---

## Metrics dashboard

- CloudWatch: data already there, managed by Terraform
- One page, last 7 days by default

| Row       | Shows                                                                   |
| --------- | ----------------------------------------------------------------------- |
| Summary   | requests, 5XX, p95 latency, % cited, blocked, estimated model cost      |
| API       | requests, 4XX, 5XX; latency p50/p95 with the 29 s limit                 |
| Lambda    | errors, throttles; duration p95; concurrency                            |
| Model     | calls, errors, throttles; latency p95; tokens                           |
| Guardrail | calls, interventions; latency p95; text units                           |
| Answers   | citations; blocked, masked, truncated, save failures; requests per user |

- Estimated model cost:
  - tokens × Claude Haiku 5.5 price in Canada (USD 0.11 input, 0.55 output per 1M tokens);
  - update `chat_model_price` when the model changes

```sh
# open the dashboard
terraform -chdir=terraform/envs/dev output -raw metrics_dashboard_url
```

---

## Cost tracking

- Cost allocation tags:
  - `Project`: resources
  - `iamPrincipal/Project`: model calls, by the role that made them
- Cost category: `aws-bedrock-ai-assistant`
- Included: evaluation runs by the project roles
- Not included: tax, model calls with personal credentials

```sh
# tag the costs since December 1 (once every 24 hours)
aws ce start-cost-allocation-tag-backfill --backfill-from 2026-12-01T00:00:00Z
# {
#     "BackfillRequest": {
#         "BackfillFrom": "2026-12-01T00:00:00Z",
#         "RequestedAt": "2026-12-22T23:48:18Z",
#         "BackfillStatus": "PROCESSING",
#         "LastUpdatedAt": "2026-12-22T23:48:18Z"
#     }
# }

# both tags: Active
aws ce list-cost-allocation-tags    \
    --tag-keys Project iamPrincipal/Project     \
    --query 'CostAllocationTags[].[TagKey, Status]'     \
    --output text

# Project                   Active
# iamPrincipal/Project      Active

# up to 24 hours later: project cost by service, month to date
aws ce get-cost-and-usage   \
    --granularity MONTHLY   \
    --metrics UnblendedCost \
    --time-period Start="$(date -u +%Y-%m-01)",End="$(date -u -d tomorrow +%Y-%m-%d)"   \
    --filter '{"CostCategories": {"Key": "aws-bedrock-ai-assistant", "Values": ["aws-bedrock-ai-assistant"]}}'  \
    --group-by Type=DIMENSION,Key=SERVICE   \
    --query 'ResultsByTime[].Groups[].[Keys[0], Metrics.UnblendedCost.Amount]'  \
    --output text
```

---

## Cost dashboard

- AWS Billing and Cost Management Dashboards: billed cost, free
- Managed in `platform`, through a CloudFormation stack in `us-east-1` (no Terraform resource yet); cost settings only, no chat data

| Widget                         | Shows                                         |
| ------------------------------ | --------------------------------------------- |
| Cost by service and month      | table, last 3 months                          |
| Monthly cost by service        | trend, last 6 months                          |
| Daily cost by service          | spikes, last month                            |
| Daily model cost by token type | input and output tokens per model, last month |

```sh
# open the billing console, then aws-bedrock-ai-assistant-cost
terraform -chdir=terraform/envs/platform output -raw cost_dashboard_url
```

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
aws cloudwatch set-alarm-state --alarm-name aws-bedrock-ai-assistant-dev-server-errors \
  --state-value ALARM --state-reason "Test"
```

---

## Monthly report

- The cost dashboard as a PDF, by email: no report Lambda, free
- The 5th of each month, 09:00 Toronto time; last month next to the month before
- The email has a link (valid 15 days) and a password, no attachment
- The schedule ends on 2029-12-01 (AWS limit: 3 years), renew before
- Recipient added by hand: the repo is public

```sh
# 1. create the report (admin, local)
terraform -chdir=terraform/envs/platform apply

# 2. add the recipient: billing console > Dashboards > aws-bedrock-ai-assistant-cost
#    > Actions > Manage email reports, then verify the email address

# 3. test: send the report now (--dry-run: check the setup only)
aws bcm-dashboards execute-scheduled-report \
    --region us-east-1  \
    --arn "$(terraform -chdir=terraform/envs/platform output -raw cost_report_arn)"

# {
#     "healthStatus": {
#         "statusCode": "HEALTHY",
#         "lastRefreshedAt": "2026-12-22T19:35:27.021000-05:00"
#     },
#     "executionTriggered": true
# }
```

---

## Decisions

**Dashboards**

- Two dashboards: metrics (is it working now?) and cost (what do we spend?)
- Not chosen: Grafana Cloud (extra vendor, data location to check), custom page (most work)

**To check**

- Guardrail and Knowledge Base costs are covered by the tag

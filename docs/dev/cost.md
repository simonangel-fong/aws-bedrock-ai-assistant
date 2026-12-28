# Monitoring - Cost

[Back](../../README.md)

- [Monitoring - Cost](#monitoring---cost)
  - [Cost tracking](#cost-tracking)
  - [Cost dashboard](#cost-dashboard)
  - [Monthly report](#monthly-report)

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

# Confirm: both tags are Active
aws ce list-cost-allocation-tags    \
    --tag-keys Project iamPrincipal/Project     \
    --query 'CostAllocationTags[].[TagKey, Status]'     \
    --output text

# iamPrincipal/Project      Active
# Project                   Active

# up to 24 hours later: project cost by service, month to date
aws ce get-cost-and-usage   \
    --granularity MONTHLY   \
    --metrics UnblendedCost \
    --time-period Start="$(date -u +%Y-%m-01)",End="$(date -u -d tomorrow +%Y-%m-%d)"   \
    --filter '{"CostCategories": {"Key": "aws-bedrock-ai-assistant", "Values": ["aws-bedrock-ai-assistant"]}}'  \
    --group-by Type=DIMENSION,Key=SERVICE   \
    --query 'ResultsByTime[].Groups[].[Keys[0], Metrics.UnblendedCost.Amount]'  \
    --output text

# Amazon Bedrock                                  1.375633198
# Amazon CloudFront                               0.0000009045
# Amazon Cognito                                  0
# Amazon DynamoDB                                 0.0007539816
# Amazon Simple Notification Service              0
# Amazon Simple Storage Service                   0.0738267478
# AmazonCloudWatch                                0.0000003141
# Claude Haiku 5.5 (Amazon Bedrock Edition)       0.12561901
# Claude Sonnet 4.6 (Amazon Bedrock Edition)      15.45084
# Claude Sonnet 5.5 (Amazon Bedrock Edition)      0.5330842
# OpenAI GPT-5.5 (Amazon Bedrock Edition)         2.30467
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
echo
```

---

## Monthly report

- The cost dashboard as a PDF, by email
- The 5th of each month, 09:00 Toronto time; last month next to the month before
- The email has a link (valid 15 days) and a password, no attachment

```sh
# 1. create the report (admin, local)
terraform -chdir=terraform/envs/platform apply

# 2. add the recipient: billing console > Dashboards > aws-bedrock-ai-assistant-cost
#    > Actions > Manage email reports, then verify the email address

# 3. test: send the report now (--dry-run: check the setup only)
aws bcm-dashboards execute-scheduled-report \
  --region us-east-1  \
  --arn "$(terraform -chdir=terraform/envs/platform output -raw csost_report_arn)"
```

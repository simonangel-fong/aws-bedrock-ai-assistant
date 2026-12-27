# Monitoring - Metrics

[Back](../../README.md)

- [Monitoring - Metrics](#monitoring---metrics)
  - [App metrics](#app-metrics)
  - [Metrics dashboard](#metrics-dashboard)

---

## App metrics

- Lambda function metrics
  - Namespace `DevOpsAssistant`
  - Dimension `FunctionName`

- Built-in metrics

| Group     | Metrics                                                      |
| --------- | ------------------------------------------------------------ |
| API       | requests, 4XX, 5XX, latency p50/p95                          |
| Lambda    | errors, throttles, duration p95, concurrency                 |
| Model     | invocations, latency, errors, throttles, input/output tokens |
| Guardrail | calls, interventions, latency, text units                    |

- Custom metrics
  - answers with/without citation, no runbook found, input blocked, output blocked, output masked, truncated answers, history save failures
  - Each metric is 0 or 1, so its average is a rate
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

```txt
The portal returns 502 after a deploy. What do I check?

How do I list files by size in Linux?

Why does 'aws s3 ls' fail? My key is AKIAIOS, secret wJalrXUtnFEMI/K7MDENG
```

```sh
export AWS_REGION=ca-central-1
FUNCTION=aws-bedrock-ai-assistant-dev-chat

# list 8 metrics
aws cloudwatch list-metrics --namespace DevOpsAssistant \
  --query 'Metrics[].MetricName' --output text

# UncitedAnswers  NoRunbookFound  HistorySaveErrors       InputBlocked    OutputBlocked   TruncatedAnswers        OutputMasked          CitedAnswers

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
# InputBlocked: 2.0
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
terraform -chdir=terraform/envs/dev output -raw monitor_metrics_dashboard_url
echo
```

---

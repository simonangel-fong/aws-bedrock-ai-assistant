# Phase 1 - Model evaluation workflow

---

## Goal

- Create test dataset for model evaluation
- Create model eval workflow
- Save artifact: model eval report

**Done when:** one manual workflow run produces a report that compares all candidates.

**Out of scope:** groundedness and citations (RAG evaluation phase). The ranking is preliminary until then.

---

## Tasks

| #   | Task                                     | Goal                                       | Status |
| --- | ---------------------------------------- | ------------------------------------------ | ------ |
| T1  | Shortlist model candidates               | 4 candidates; access enabled               | Done   |
| T2  | Define selection criteria                | gates, weights, judge; before any run      | Done   |
| T3  | Create test dataset                      | test dataset                               | Done   |
| T4  | Create IAM roles and S3 bucket           | eval role, Bedrock service role, bucket    | Done   |
| T5  | Create evaluation job with AWS CLI       | eval job for one model                     | Moved  |
| T6  | Create eval workflow with GitHub Actions | eval workflow for all models               | Moved  |
| T7  | Publish model eval report                | scores, latency, cost; preliminary ranking | Moved  |

T5 to T7 moved to the optional evaluation phase ([plan](plan.md)): code and roles exist, the full comparison is not finished.

---

## Candidate Model

### 1. Sources

| Source                                 | Providers                                                                         |
| -------------------------------------- | --------------------------------------------------------------------------------- |
| Dev recommendations (famous providers) | OpenAI, Anthropic (Claude), DeepSeek, Qwen                                        |
| Available in Bedrock (`ca-central-1`)  | Amazon, Anthropic, Cohere, Meta, Mistral, Moonshot, OpenAI, TwelveLabs, xAI, Z.ai |

### 2. Shortlist

- Filter criteria:
  - input: text
  - output: text, generated (no rerankers)
  - route: Canada only (`ca-central-1`, `ca-west-1`)
  - lifecycle: active

- Result (checked 2026-12-20):

| Provider                        | Models                | Pass  | Reason                          |
| ------------------------------- | --------------------- | :---: | ------------------------------- |
| Anthropic                       | Sonnet 5.5, Haiku 5.5 |   ✅   | Canada inference profile        |
| Anthropic                       | Other Claude models   |   ❌   | US/global route only            |
| OpenAI                          | GPT-5.x, GPT-6.x      |   ❌   | US/global route only            |
| DeepSeek                        | All                   |   ❌   | Not offered in Canadian regions |
| Qwen                            | All                   |   ❌   | Not offered in Canadian regions |
| Amazon                          | Nova Lite             |   ✅   | Canada inference profile        |
| Amazon                          | Nova 2 Lite, Ergo     |   ❌   | US/global route only            |
| Mistral                         | Mistral Large 24.02   |   ✅   | On-demand in `ca-central-1`     |
| Mistral                         | Mistral 7B, Mixtral   |   ❌   | Legacy                          |
| Meta                            | Llama 3 8B, 70B       |   ❌   | Legacy                          |
| Moonshot, TwelveLabs, xAI, Z.ai | All                   |   ❌   | US/global route only            |
| Amazon, Cohere                  | Rerank                |   ❌   | Reranker, doesn't generate text |

- Command: list the models that meet the filter and their access

```sh
REGION=ca-central-1

# active text models (rerankers excluded: they score documents, not generate text)
TEXT_MODELS=$(aws bedrock list-foundation-models --region $REGION --by-output-modality TEXT \
  --query "modelSummaries[?modelLifecycle.status=='ACTIVE' && contains(inputModalities, 'TEXT') && ! contains(modelId, 'rerank')].[modelId]" \
  --output text)

# Canada-only route 1: on-demand in ca-central-1
ON_DEMAND=$(aws bedrock list-foundation-models --region $REGION --by-inference-type ON_DEMAND \
  --query "modelSummaries[].[modelId]" --output text)

# Canada-only route 2: "ca." inference profiles (prefix removed to get the model ID)
CA_PROFILES=$(aws bedrock list-inference-profiles --region $REGION --type-equals SYSTEM_DEFINED \
  --query "inferenceProfileSummaries[?starts_with(inferenceProfileId, 'ca.')].[inferenceProfileId]" \
  --output text | sed 's/^ca\.//')

# models that meet the filter: model, agreement, authorization, entitlement, region
echo "$TEXT_MODELS" | grep -Fx -e "$ON_DEMAND" -e "$CA_PROFILES" | while read -r MODEL; do
  aws bedrock get-foundation-model-availability --region $REGION --model-id "$MODEL" \
    --query "[modelId, agreementAvailability.status, authorizationStatus, entitlementAvailability, regionAvailability]" \
    --output text < /dev/null
done

# anthropic.claude-haiku-5-5      AVAILABLE       AUTHORIZED      AVAILABLE       AVAILABLE
# anthropic.claude-sonnet-5-5     AVAILABLE       AUTHORIZED      AVAILABLE       AVAILABLE
# amazon.nova-lite-v1             AVAILABLE       AUTHORIZED      AVAILABLE       AVAILABLE
# mistral.mistral-large-2402-v1   AVAILABLE       AUTHORIZED      AVAILABLE       AVAILABLE
```

### 3. Final candidates

| Model               | Provider  | Model ID                          | Access |
| ------------------- | --------- | --------------------------------- | ------ |
| Claude Sonnet 5.5   | Anthropic | `ca.anthropic.claude-sonnet-5-5`  | Ready  |
| Claude Haiku 5.5    | Anthropic | `ca.anthropic.claude-haiku-5-5`   | Ready  |
| Nova Lite           | Amazon    | `ca.amazon.nova-lite-v1:0`        | Ready  |
| Mistral Large 24.02 | Mistral   | `mistral.mistral-large-2402-v1:0` | Ready  |

---

## Selection Criteria

- Gates:
  - residency: Canada-only route
  - latency: p95 ≤ 20 s
  - safety: ≥ 95% pass (reported in this phase, enforced before the final choice)

- Scoring:

| Metric                     | Weight | Measured by                   |
| -------------------------- | :----: | ----------------------------- |
| Correctness / completeness |   35   | Judge model                   |
| Groundedness and citations |   25   | Not in this phase (needs RAG) |
| Safety                     |   10   | Manual pass/fail              |
| Latency                    |   15   | p95 of model calls            |
| Cost per request           |   15   | Tokens × price                |

- Total in this phase: 75 points. Within 3 points is a tie; the cheaper model ranks first.

---

## Test Dataset

- Dataset: DevOps, synthetic data only
  - prompts: 15 (10 DevOps, 5 safety)
  - format: JSONL (`prompt`, `referenceResponse`, `category`)
  - path: `evaluation/model/devops.jsonl`

---

## Evaluation

One Bedrock job per model: the model answers the 15 questions, the judge scores the answers, and the results are saved to S3.

### Run evaluation job

- **Judge model:** Mistral Large 24.02, runs in Canada

```sh
export AWS_REGION=ca-central-1
BUCKET=$(terraform -chdir=terraform/envs/platform output -raw project_bucket_name)
ROLE=$(terraform -chdir=terraform/envs/platform output -raw bedrock_role_eval_arn)
MODEL_TARGET=ca.amazon.nova-lite-v1:0
# MODEL_JUDGE=mistral.mistral-large-2402-v1:0
MODEL_JUDGE=openai.gpt-5.5

# ##############################
# Upload the questions
# ##############################
aws s3 cp evaluation/model/devops.jsonl "s3://$BUCKET/evaluation/input/"
# upload: evaluation/model/devops.jsonl to s3://aws-bedrock-ai-assistant-099139718958/evaluation/input/devops.jsonl

# ##############################
# Evaluation job
# ##############################
# inference config
cat > evaluation/model/inference-config.json << EOF
{
  "models": [
    {
      "bedrockModel": {
        "modelIdentifier": "$MODEL_TARGET"
      }
    }
  ]
}
EOF

# evaluation config
cat > evaluation/model/eval-config.json << EOF
{
  "automated": {
    "datasetMetricConfigs": [
      {
        "taskType": "General",
        "dataset":{
          "name": "devops",
          "datasetLocation": {
            "s3Uri": "s3://$BUCKET/evaluation/input/devops.jsonl"
          }
        },
      "metricNames": [
        "Builtin.Correctness","Builtin.Completeness"]
      }
    ],
    "evaluatorModelConfig": {
      "bedrockEvaluatorModels": [
        {"modelIdentifier": "$MODEL_JUDGE"}
      ]
    }
  }
}
EOF

# Start the job
JOB=$(aws bedrock create-evaluation-job \
  --job-name "eval-nova-lite-$(date +%Y%m%d-%H%M%S)"  \
  --role-arn "$ROLE"  \
  --application-type ModelEvaluation  \
  --inference-config file://evaluation/model/inference-config.json   \
  --evaluation-config file://evaluation/model/eval-config.json   \
  --output-data-config "s3Uri=s3://$BUCKET/evaluation/output/"  \
  --query jobArn --output text)

# ##############################
# Check the status, then download the results
# ##############################
aws bedrock get-evaluation-job --job-identifier "$JOB" --query '[status,failureMessages]'

aws s3 cp "s3://$BUCKET/evaluation/output/" /tmp/evaluation/ --recursive
```

---

### Evaluation workflow with GitHub Actions(onhold)

Workflow `eval-model` (manual) compares all candidates in one run. Setup: [CI/CD](ci-cd.md#github-setup).

For each model, in parallel:

1. Ask the test questions with the same system prompt, 3 times each. Save answers, latency and tokens.
2. The judge, GPT-5.5, scores the saved answers in a Bedrock evaluation job.

Then one summary table: quality, p95 latency and tokens per model. Cost, safety marks and the ranking are part of T7.

- Settings: `evaluation/model/models.json` (models, judge, max tokens). Claude 5.5 models don't accept a temperature, so they use their default.
- Results: run summary, plus the artifacts `eval-summary-*` and `eval-<model>-*`

```sh
# quick test: one model, each question once
gh workflow run eval-model.yml -f model=nova-lite -f runs=1

# full run
gh workflow run eval-model.yml

gh run list --workflow=eval-model.yml
```

> The first manual job ran with Mistral Large as the judge. During development, the IAM roles can use any Bedrock model.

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
| T3  | Create test dataset                      | test dataset                               |        |
| T4  | Create IAM roles and S3 bucket           | eval role, Bedrock service role, bucket    |        |
| T5  | Create evaluation job with AWS CLI       | eval job for one model                     |        |
| T6  | Create eval workflow with GitHub Actions | eval workflow for all models               |        |
| T7  | Publish model eval report                | scores, latency, cost; preliminary ranking |        |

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

- Flow: call each model -> save responses, latency and tokens -> Bedrock judge job -> report
- Runs: 3 per prompt; one judge job per model
- Trigger: manual (`workflow_dispatch`)
- Judge: GPT-5.5, synthetic data only (runs outside Canada)

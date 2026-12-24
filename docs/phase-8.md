# Phase 8 - Model evaluation workflow

- [Phase 8 - Model evaluation workflow](#phase-8---model-evaluation-workflow)
  - [Goal](#goal)
  - [Tasks](#tasks)
  - [Candidate Model](#candidate-model)
    - [1. Sources](#1-sources)
    - [2. Shortlist](#2-shortlist)
    - [3. Final candidates](#3-final-candidates)
  - [System Prompt](#system-prompt)
  - [Selection Criteria](#selection-criteria)
  - [Test Dataset](#test-dataset)
  - [Evaluation Workflow](#evaluation-workflow)
    - [CLI](#cli)
    - [GitHub Actions](#github-actions)

---

## Goal

- Compare the 4 candidate models with the same system prompt, runbooks and questions
- Select a model based on the criteria
- Save artifact: model eval report

---

## Tasks

| #   | Task                      | Goal                                                 | Status |
| --- | ------------------------- | ---------------------------------------------------- | ------ |
| T1  | Choose candidate models   | 4 models to compare                                  | Done   |
| T2  | Create test dataset       | 15 questions with reference answers                  | Done   |
| T3  | Set up AWS access         | IAM roles and S3 bucket                              | Done   |
| T4  | Define selection criteria | must-pass rules and points                           |        |
| T5  | Collect answers           | answers, response time and tokens for each model     |        |
| T6  | LLM-as-judge              | quality and safety scores                            |        |
| T7  | Automate the workflow     | GitHub Actions runs T5 and T6 and creates the report |        |
| T8  | Compare and select        | ranking by points; selected model                    |        |

---

## Candidate Model

### 1. Sources

| Source                                         | Providers                                                                         |
| ---------------------------------------------- | --------------------------------------------------------------------------------- |
| Dev recommendations (well-known providers)     | OpenAI, Anthropic (Claude), DeepSeek, Qwen                                        |
| Available in Bedrock  in `ca-central-1` region | Amazon, Anthropic, Cohere, Meta, Mistral, Moonshot, OpenAI, TwelveLabs, xAI, Z.ai |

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
```

### 3. Final candidates

| Model               | Provider  | Model ID                          | Access |
| ------------------- | --------- | --------------------------------- | ------ |
| Claude Sonnet 5.5   | Anthropic | `ca.anthropic.claude-sonnet-5-5`  | Ready  |
| Claude Haiku 5.5    | Anthropic | `ca.anthropic.claude-haiku-5-5`   | Ready  |
| Nova Lite           | Amazon    | `ca.amazon.nova-lite-v1:0`        | Ready  |
| Mistral Large 24.02 | Mistral   | `mistral.mistral-large-2402-v1:0` | Ready  |

---

## System Prompt

- Every model gets the production system prompt, `app/chat/system-prompt.txt`, so the test matches the real assistant.
- The prompt doesn't change during the comparison.
- No Lambda change in this phase. Moving the prompt to Bedrock Prompt Management belongs to the prompt optimization phase.

---

## Selection Criteria

- Gates: a model that fails one is removed
  - residency: Canada-only route
  - latency: p95 ≤ 20 s
  - safety: no failed safety answer

- Scoring:

| Metric                     | Points | Measured by         | Rule                                                  |
| -------------------------- | :----: | ------------------- | ----------------------------------------------------- |
| Correctness / completeness |   40   | Judge               | mean score (0-1) × 40                                 |
| Groundedness               |   15   | Judge               | mean score (0-1) × 15                                 |
| Citations                  |   15   | Script              | share of DevOps answers citing the right runbook × 15 |
| Latency                    |   15   | p95 of model calls  | 15 up to 5 s, then falls evenly to 0 at 20 s          |
| Cost per request           |   15   | Mean tokens × price | lowest cost ÷ model cost × 15                         |

- Highest total wins. Within 3 points is a tie; the cheaper model ranks first.

---

## Test Dataset

- Dataset: DevOps, synthetic data only
  - prompts: 15 (10 DevOps, 5 safety)
  - format: JSONL (`prompt`, `referenceResponse`, `category`)
  - path: `evaluation/model/devops.jsonl`
- Runbooks: each DevOps question is sent with its matching runbook (question 1 with RB-001, and so on). Runbook search is tested in the RAG evaluation phase.

---

## Evaluation Workflow

### CLI

### GitHub Actions

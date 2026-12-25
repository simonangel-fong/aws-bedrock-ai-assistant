# Phase 11 - RAG evaluation

---

## Goal

- Select the search method, prompt and model to deploy
- Create a repeatable RAG evaluation workflow
- Save artifact: RAG eval report

---

## Tasks

| #   | Task                       | Goal                                           | Status |
| --- | -------------------------- | ---------------------------------------------- | ------ |
| T1  | Define retrieval criteria  | how to compare the search methods              |        |
| T2  | Prepare test dataset       | questions for retrieval and generation         |        |
| T3  | Evaluate retrieval         | default or reranker selected                   |        |
| T4  | Define generation criteria | how to compare the model + prompt combinations |        |
| T5  | Optimize prompts           | candidate prompts for each model               |        |
| T6  | Evaluate generation        | model + prompt selected                        |        |
| T7  | Automate the workflow      | GitHub Actions creates the report              |        |
| T8  | Release                    | selected combination live on `dev`             |        |
| T9  | Clean up documents         | `plan.md` and `phase-10.md` match this phase   |        |

---

## Evaluation

```
app response quality = retrieval + generation
                     = retrieval + system prompt + model
```

---

## Retrieval Evaluation

### Evaluation Criteria

| Bedrock metric    | Question                                            |
| ----------------- | --------------------------------------------------- |
| Context relevance | Is the retrieved text relevant to the question?     |
| Context coverage  | Does the retrieved text cover the reference answer? |

- Select the method with the higher scores.
- If the scores are about equal, keep the default.

### Test dataset

- Path: `evaluation/rag/retrieval.jsonl`
- 17 questions with reference answers, covering all 10 runbooks
- Synthetic data only

### Plan

Measure how well the search finds the right content, then select the best search method.

| Step                       | What to do                                         | Result                       |
| -------------------------- | -------------------------------------------------- | ---------------------------- |
| 1. Prepare                 | add the permissions, upload the 17 questions to S3 | ready to run                 |
| 2. Test the default search | run a Bedrock evaluation job                       | scores of the current search |
| 3. Test the reranker       | run the same job with the reranker on              | scores with the reranker     |
| 4. Compare                 | put both sets of scores in one table               | search method selected       |

### Evaluation - Default

```sh
# set the variables
export AWS_REGION=ca-central-1
BUCKET=$(terraform -chdir=terraform/envs/platform output -raw project_bucket_name)
ROLE=$(terraform -chdir=terraform/envs/platform output -raw bedrock_role_eval_arn)
KNOWLEDGE_BASE_ID=$(terraform -chdir=terraform/envs/dev output -raw knowledge_base_id)

EVALUATOR_MODEL="global.anthropic.claude-sonnet-4-6"

# create the job file
cat > /tmp/rag-default.json <<EOF
{
  "jobName": "rag-default-$(date +%Y%m%d-%H%M%S)",
  "roleArn": "$ROLE",
  "applicationType": "RagEvaluation",
  "evaluationConfig": {
    "automated": {
      "datasetMetricConfigs": [{
        "taskType": "General",
        "dataset": {
          "name": "retrieval",
          "datasetLocation": { "s3Uri": "s3://$BUCKET/evaluation/input/retrieval.jsonl" }
        },
        "metricNames": ["Builtin.ContextRelevance", "Builtin.ContextCoverage"]
      }],
      "evaluatorModelConfig": {
        "bedrockEvaluatorModels": [{ "modelIdentifier": "$EVALUATOR_MODEL" }]
      }
    }
  },
  "inferenceConfig": {
    "ragConfigs": [{
      "knowledgeBaseConfig": {
        "retrieveConfig": {
          "knowledgeBaseId": "$KNOWLEDGE_BASE_ID",
          "knowledgeBaseRetrievalConfiguration": {
            "vectorSearchConfiguration": { "numberOfResults": 3 }
          }
        }
      }
    }]
  },
  "outputDataConfig": { "s3Uri": "s3://$BUCKET/evaluation/output/rag-default/" }
}
EOF

# start the job
JOB=$(aws bedrock create-evaluation-job \
  --cli-input-json file:///tmp/rag-default.json \
  --query jobArn --output text)

# check the status until it shows Completed
aws bedrock get-evaluation-job --job-identifier "$JOB" --query '[status,failureMessages]'
# [
#     "Completed",
#     null
# ]

# download the results
aws s3 cp "s3://$BUCKET/evaluation/output/rag-default/" evaluation/rag/results/default/ --recursive
```

---

### Evaluation - Reranker

```sh
# use the variables from "Evaluation - Default", plus the reranker
RERANKER_MODEL_ARN="arn:aws:bedrock:$AWS_REGION::foundation-model/amazon.rerank-v1:0"

# create the job file
cat > /tmp/rag-reranker.json <<EOF
{
  "jobName": "rag-reranker-$(date +%Y%m%d-%H%M%S)",
  "roleArn": "$ROLE",
  "applicationType": "RagEvaluation",
  "evaluationConfig": {
    "automated": {
      "datasetMetricConfigs": [{
        "taskType": "General",
        "dataset": {
          "name": "retrieval",
          "datasetLocation": { "s3Uri": "s3://$BUCKET/evaluation/input/retrieval.jsonl" }
        },
        "metricNames": ["Builtin.ContextRelevance", "Builtin.ContextCoverage"]
      }],
      "evaluatorModelConfig": {
        "bedrockEvaluatorModels": [{ "modelIdentifier": "$EVALUATOR_MODEL" }]
      }
    }
  },
  "inferenceConfig": {
    "ragConfigs": [{
      "knowledgeBaseConfig": {
        "retrieveConfig": {
          "knowledgeBaseId": "$KNOWLEDGE_BASE_ID",
          "knowledgeBaseRetrievalConfiguration": {
            "vectorSearchConfiguration": {
              "numberOfResults": 10,
              "rerankingConfiguration": {
                "type": "BEDROCK_RERANKING_MODEL",
                "bedrockRerankingConfiguration": {
                  "modelConfiguration": { "modelArn": "$RERANKER_MODEL_ARN" },
                  "numberOfRerankedResults": 3
                }
              }
            }
          }
        }
      }
    }]
  },
  "outputDataConfig": { "s3Uri": "s3://$BUCKET/evaluation/output/rag-reranker/" }
}
EOF

# start the job
JOB=$(aws bedrock create-evaluation-job \
  --cli-input-json file:///tmp/rag-reranker.json \
  --query jobArn --output text)

# check the status until it shows Completed
aws bedrock get-evaluation-job --job-identifier "$JOB" --query '[status,failureMessages]'

# download the results
aws s3 cp "s3://$BUCKET/evaluation/output/rag-reranker/" evaluation/rag/results/reranker/ --recursive
```

### Comparison

Judge: Claude Sonnet 4.6, 17 questions

| Metric                     | Default | Reranker |
| -------------------------- | ------- | -------- |
| Context relevance          | 0.36    | 0.37     |
| Context coverage           | 1.00    | 1.00     |
| Right runbook ranked first | 17 / 17 | 17 / 17  |

**Selected: default search.** The scores are about equal, and the reranker adds cost to every search.

---

## Generation Evaluation

### Evaluation Criteria

| Bedrock metric     | Question                                                |
| ------------------ | ------------------------------------------------------- |
| Correctness        | Is the answer right?                                    |
| Completeness       | Does the answer cover every part of the question?       |
| Faithfulness       | Does the answer stay true to the retrieved runbooks?    |
| Citation precision | Are the cited runbooks the ones the answer really used? |

- Compare model + prompt combinations on the same questions, with the same judge.
- Select the combination with the highest average of the four scores.
- If the averages are about equal, select the cheaper one.

### Test dataset

### Model candidates

| Model            | Provider  | Model ID                        | Role      |
| ---------------- | --------- | ------------------------------- | --------- |
| Claude Haiku 5.5 | Anthropic | `ca.anthropic.claude-haiku-5-5` | current   |
| Nova Lite        | Amazon    | `ca.amazon.nova-lite-v1:0`      | candidate |

### Prompt optimization

Create one improved system prompt for each model with Bedrock Advanced Prompt Optimization.

| Step        | What to do                                                                  | Result                   |
| ----------- | --------------------------------------------------------------------------- | ------------------------ |
| 1. Prepare  | build the input file: prompt, tuning questions, runbooks, reference answers | input file in S3         |
| 2. Optimize | run one job for both models                                                 | one new prompt per model |
| 3. Review   | check that the new prompts keep the rules                                   | prompts approved         |
| 4. Save     | save both prompts in the repo                                               | candidates for T6        |

- Input file: `evaluation/rag/prompt-optimization.jsonl`
- Questions: `evaluation/rag/tuning.jsonl` (36). `final-check.jsonl` (20) is kept for T6.
- Judge: Claude Sonnet 4.6, using the generation criteria
- Optimized prompts: `evaluation/rag/prompts/`, one per model, edited after the review
- Not rewritten: the rules on privacy, medical advice, citations and instructions hidden in logs or runbooks

---

```sh
# set the variables
export AWS_REGION=ca-central-1
BUCKET=$(terraform -chdir=terraform/envs/platform output -raw project_bucket_name)

# upload the input file
aws s3 cp evaluation/rag/prompt-optimization.jsonl "s3://$BUCKET/evaluation/input/prompt-optimization.jsonl"
# upload: evaluation/rag/prompt-optimization.jsonl to s3://aws-bedrock-ai-assistant-099139718958/evaluation/input/prompt-optimization.jsonl

# create the job file
cat > /tmp/prompt-optimization.json <<EOF
{
  "jobName": "prompt-optimization-$(date +%Y%m%d-%H%M%S)",
  "inputConfig": { "s3Uri": "s3://$BUCKET/evaluation/input/prompt-optimization.jsonl" },
  "outputConfig": { "s3Uri": "s3://$BUCKET/evaluation/output/prompt-optimization/" },
  "modelConfigurations": [
    { "modelId": "ca.anthropic.claude-haiku-5-5", "inferenceConfig": { "maxTokens": 2048 } },
    { "modelId": "ca.amazon.nova-lite-v1:0", "inferenceConfig": { "maxTokens": 2048 } }
  ]
}
EOF

# start the job
JOB=$(aws bedrock create-advanced-prompt-optimization-job \
  --cli-input-json file:///tmp/prompt-optimization.json \
  --query jobArn --output text)

# check the status until it shows Completed
aws bedrock get-advanced-prompt-optimization-job --job-identifier "$JOB" --query '[jobStatus,failureMessage]'

# download the results
aws s3 cp "s3://$BUCKET/evaluation/output/prompt-optimization/" evaluation/rag/results/prompt-optimization/ --recursive
```

### Evaluations

### Comparison

---

## GitHub Action workflow

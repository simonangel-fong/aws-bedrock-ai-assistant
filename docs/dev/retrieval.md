# Retrieval evaluation

[Back](../../README.md)

- [Retrieval evaluation](#retrieval-evaluation)
  - [Define Evaluation Criteria](#define-evaluation-criteria)
  - [Test dataset](#test-dataset)
  - [Evaluation](#evaluation)
    - [S3 Vector Default Setting](#s3-vector-default-setting)
    - [S3 Vector Reranker Setting](#s3-vector-reranker-setting)
  - [Comparison](#comparison)
  - [GitHub Action workflow](#github-action-workflow)

---

## Define Evaluation Criteria

| Bedrock metric    | Question                                            |
| ----------------- | --------------------------------------------------- |
| Context relevance | Is the retrieved text relevant to the question?     |
| Context coverage  | Does the retrieved text cover the reference answer? |

- Selection rule:
  - Select the method with the higher scores.
  - If the scores are about equal, keep the default.

---

## Test dataset

- Path: `evaluation/rag-retrieval/retrieval.jsonl`
- 17 questions with reference answers, covering all 10 runbooks
- Synthetic data only

---

## Evaluation

### S3 Vector Default Setting

```sh
# set the variables
export AWS_REGION=ca-central-1
ROLE=$(terraform -chdir=terraform/envs/platform output -raw bedrock_role_eval_arn)
KNOWLEDGE_BASE_ID=$(terraform -chdir=terraform/envs/dev output -raw knowledge_base_id)

S3_BUCKET=$(terraform -chdir=terraform/envs/platform output -raw project_bucket_name)
S3_DATASET="s3://$S3_BUCKET/evaluation/retrieval/input/dataset.jsonl"
S3_OUTPUT_PATH="s3://$S3_BUCKET/evaluation/retrieval/output/"

JOB_NAME="$(date +%Y%m%d-%H%M%S)-retrieval-s3-vector-default"

EVALUATOR_MODEL="global.anthropic.claude-sonnet-4-6"

# upload the input file
aws s3 cp evaluation/retrieval/input/dataset.jsonl $S3_DATASET

# create the job file
cat > /tmp/eval-retrieval-s3-vector-default.json <<EOF
{
  "jobName": "$JOB_NAME",
  "roleArn": "$ROLE",
  "applicationType": "RagEvaluation",
  "evaluationConfig": {
    "automated": {
      "datasetMetricConfigs": [{
        "taskType": "General",
        "dataset": {
          "name": "retrieval",
          "datasetLocation": { "s3Uri": "$S3_DATASET" }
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
  "outputDataConfig": { "s3Uri": "$S3_OUTPUT_PATH" }
}
EOF

# start the job
JOB=$(aws bedrock create-evaluation-job \
  --cli-input-json file:///tmp/eval-retrieval-s3-vector-default.json \
  --query jobArn --output text)

# check the status until it shows Completed
aws bedrock get-evaluation-job --job-identifier "$JOB" --query '[status,failureMessages]'
# [
#     "Completed",
#     null
# ]

# download the results
aws s3 cp "s3://$BUCKET/evaluation/retrieval/output/$JOB_NAME/" evaluation/retrieval/output/$JOB_NAME/ --recursive
```

---

### S3 Vector Reranker Setting

```sh
JOB_NAME_REEANKER="$(date +%Y%m%d-%H%M%S)-retrieval-s3-vector-reranker"
RERANKER_MODEL_ARN="arn:aws:bedrock:$AWS_REGION::foundation-model/amazon.rerank-v1:0"

# create the job file
cat > /tmp/config-eval-retrieval-s3-vector-reranker.json <<EOF
{
  "jobName": "$JOB_NAME_REEANKER",
  "roleArn": "$ROLE",
  "applicationType": "RagEvaluation",
  "evaluationConfig": {
    "automated": {
      "datasetMetricConfigs": [{
        "taskType": "General",
        "dataset": {
          "name": "retrieval",
          "datasetLocation": { "s3Uri": "$S3_DATASET" }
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
  "outputDataConfig": { "s3Uri": "$S3_OUTPUT_PATH" }
}
EOF

# start the job
JOB=$(aws bedrock create-evaluation-job \
  --cli-input-json file:///tmp/config-eval-retrieval-s3-vector-reranker.json \
  --query jobArn --output text)

# check the status until it shows Completed
aws bedrock get-evaluation-job --job-identifier "$JOB" --query '[status,failureMessages]'
# [
#     "Completed",
#     null
# ]

# download the results
aws s3 cp "s3://$BUCKET/evaluation/retrieval/output/$JOB_NAME_REEANKER/" evaluation/retrieval/output/$JOB_NAME_REEANKER/ --recursive
```

## Comparison

Judge: Claude Sonnet 4.6, 17 questions

| Metric                     | Default | Reranker |
| -------------------------- | ------- | -------- |
| Context relevance          | 0.36    | 0.37     |
| Context coverage           | 1.00    | 1.00     |
| Right runbook ranked first | 17 / 17 | 17 / 17  |

**Selected: default search.**
- The scores are about equal, and the reranker adds cost to every search.

---

## GitHub Action workflow

- Workflow: `eval-retrieval`
- Trigger: manual, from `master` only
- Input: `method` = `default`, `reranker` or `both`
- Result: scores in the run summary, details in the `eval-retrieval-*` artifact

```sh
gh workflow run eval-retrieval.yml -f method=default

gh run watch "$(gh run list --workflow=eval-retrieval.yml -L 1 --json databaseId --jq '.[0].databaseId')"
```

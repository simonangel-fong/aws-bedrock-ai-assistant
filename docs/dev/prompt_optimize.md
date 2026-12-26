# Prompt optimization

- [Prompt optimization](#prompt-optimization)
  - [Evaluation Criteria](#evaluation-criteria)
  - [Test dataset](#test-dataset)
  - [Optimization Assets](#optimization-assets)
  - [Prompt optimization](#prompt-optimization-1)
  - [Comparison](#comparison)
  - [GitHub Actions workflow](#github-actions-workflow)

Create one improved system prompt for each model with Bedrock Advanced Prompt Optimization.

---

## Evaluation Criteria

| Bedrock metric     | Question                                                |
| ------------------ | ------------------------------------------------------- |
| Correctness        | Is the answer right?                                    |
| Completeness       | Does the answer cover every part of the question?       |
| Faithfulness       | Does the answer stay true to the retrieved runbooks?    |
| Citation precision | Are the cited runbooks the ones the answer really used? |

---

## Test dataset

- Path: `evaluation/rag/retrieval.jsonl`
- 17 questions with reference answers, covering all 10 runbooks
- Synthetic data only

---

## Optimization Assets

- Input file: `evaluation/rag/prompt-optimization.jsonl`
- Optimized prompts:
  - `evaluation/rag/prompts/`
  - one per model, edited after the review
- Judge: `Claude Sonnet 4.6`

---

## Prompt optimization

```sh
# set the variables
export AWS_REGION=ca-central-1
S3_BUCKET=$(terraform -chdir=terraform/envs/platform output -raw project_bucket_name)
S3_INPUT_TEMPLATE="s3://$S3_BUCKET/prompt-optimization/input/template.jsonl"
S3_OUTPUT_PATH="s3://$S3_BUCKET/prompt-optimization/output/"
JOB_NAME=$(date +%Y%m%d-%H%M%S)-haiku-5-5-nova-lite-v1

# upload the input file
aws s3 cp prompt-optimization/input/template.jsonl $S3_INPUT_TEMPLATE

# create the job file
cat > /tmp/prompt-optimization.json <<EOF
{
  "jobName": "$JOB_NAME",
  "inputConfig": { "s3Uri": "$S3_INPUT_TEMPLATE" },
  "outputConfig": { "s3Uri": "$S3_OUTPUT_PATH" },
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
aws bedrock get-advanced-prompt-optimization-job  \
  --job-identifier "$JOB"   \
  --query '[jobStatus,failureMessage]'

# [
#     "Completed",
#     null
# ]

# download the results
aws s3 cp "$S3_OUTPUT_PATH" prompt-optimization/output/ --recursive
```

---

## Comparison

Job: `20261225-213929-haiku-5-5-nova-lite-v1`, judge: Claude Sonnet 4.6, 36 questions

| Metric                     | Haiku 5.5, current | Haiku 5.5, optimized | Nova Lite, current | Nova Lite, optimized |
| -------------------------- | ------------------ | -------------------- | ------------------ | -------------------- |
| **Average score**          | 0.90               | **0.94**             | 0.65               | **0.74**             |
| Lowest score               | 0.68               | 0.83                 | 0.05               | 0.28                 |
| Better / same / worse      |                    | 21 / 8 / 7           |                    | 26 / 3 / 7           |
| Input tokens per question  | 1,086              | 3,246                | 739                | 1,665                |
| Output tokens per question | 742                | 904                  | 241                | 212                  |
| Average latency            | 3.5 s              | 4.0 s                | 0.9 s              | 0.9 s                |
| Cost per 1,000 questions   | $0.53              | $0.85                | $0.11              | $0.16                |

- Score: one overall score per answer, from 0 to 1, for the four criteria together.
- Haiku 5.5: small gain (+0.04), but 62% higher cost and a slower first word (1.6 s to 2.9 s).
- Nova Lite: larger gain (+0.09), but still below Haiku 5.5 with the current prompt.
- The scores are optimistic: the prompts were optimized and scored on the same questions. The Nova Lite prompt even contains examples taken from them.

**Result: one candidate prompt per model.** The final choice is made in the generation evaluation, on separate questions.

---

## GitHub Actions workflow

- Workflow: `prompt-optimization`
- Trigger: manual, from `master` only
- Input: `model` = `all`, `claude-haiku-5-5` or `nova-lite`
- Steps:
  1. Upload `prompt-optimization/input/template.jsonl` to S3
  2. Start the optimization job and wait for it (about 20 to 25 minutes)
  3. Compare the current and optimized prompts in the run summary
  4. Save the prompts and the full results in the `prompt-optimization-*` artifact
- The workflow doesn't commit or deploy the prompts.

```sh
# run the workflow
gh workflow run prompt-optimization.yml -f model=all

# wait for the run
RUN_ID=$(gh run list --workflow=prompt-optimization.yml -L 1 --json databaseId --jq '.[0].databaseId')
gh run watch "$RUN_ID"

# download the results
gh run download "$RUN_ID" --dir prompt-optimization/output/
```

- After the run:
  1. Review the prompts and copy them to `prompt-optimization/prompts/`
  2. Run the [generation evaluation](generation.md) to select the model and prompt

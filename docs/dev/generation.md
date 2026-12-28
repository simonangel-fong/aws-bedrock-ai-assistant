# Generation evaluation

[Back](../../README.md)

- [Generation evaluation](#generation-evaluation)
  - [Evaluation Criteria](#evaluation-criteria)
  - [Model and prompt](#model-and-prompt)
  - [Generate answers](#generate-answers)
  - [Generation evaluation](#generation-evaluation-1)
  - [Comparison](#comparison)
  - [Decision](#decision)
  - [GitHub Actions workflow](#github-actions-workflow)

---

## Evaluation Criteria

| Bedrock metric     | Question                                                |
| ------------------ | ------------------------------------------------------- |
| Correctness        | Is the answer right?                                    |
| Completeness       | Does the answer cover every part of the question?       |
| Faithfulness       | Does the answer stay true to the retrieved runbooks?    |
| Citation precision | Are the cited runbooks the ones the answer really used? |

- Compare model + prompt combinations on the same questions, with the same judge.
- Select the combination with the highest average of the four scores.
- If the averages are about equal, select the cheaper one.

---

## Model and prompt

- Model candidates

| Model            | Provider  | Model ID                        | Role      |
| ---------------- | --------- | ------------------------------- | --------- |
| Claude Haiku 5.5 | Anthropic | `ca.anthropic.claude-haiku-5-5` | current   |
| Nova Lite        | Amazon    | `ca.amazon.nova-lite-v1:0`      | candidate |

- new prompts have been created with Prompt optimization

---

## Generate answers

- Model and prompt matrix

| Combination | Name            | Model     | Prompt    |
| ----------- | --------------- | --------- | --------- |
| A           | haiku-current   | Haiku 5.5 | current   |
| B           | haiku-optimized | Haiku 5.5 | optimized |
| C           | nova-current    | Nova Lite | current   |
| D           | nova-optimized  | Nova Lite | optimized |

```sh
# set the variables
export AWS_REGION=ca-central-1
export KNOWLEDGE_BASE_ID=$(terraform -chdir=terraform/envs/dev output -raw knowledge_base_id)
export GUARDRAIL_ID=$(terraform -chdir=terraform/envs/dev output -raw guardrail_id)
export GUARDRAIL_VERSION=$(terraform -chdir=terraform/envs/dev output -raw guardrail_version)

HAIKU=ca.anthropic.claude-haiku-5-5
NOVA=ca.amazon.nova-lite-v1:0

# Combination: A
uv run evaluation/generation/generate_answers.py --name haiku-current --model $HAIKU
# haiku-current: 17 answers, {'inputTokens': 17808, 'outputTokens': 13959}

# Combination: B
uv run evaluation/generation/generate_answers.py --name haiku-optimized --model $HAIKU --prompt prompt-optimization/prompts/claude-haiku-5-5.txt
# haiku-optimized: 17 answers, {'inputTokens': 54528, 'outputTokens': 16744}

# Combination: C
uv run evaluation/generation/generate_answers.py --name nova-current --model $NOVA
# nova-current: 17 answers, {'inputTokens': 12139, 'outputTokens': 3890}

# Combination: D
uv run evaluation/generation/generate_answers.py --name nova-optimized --model $NOVA --prompt prompt-optimization/prompts/nova-lite.txt
# nova-optimized: 17 answers, {'inputTokens': 27881, 'outputTokens': 4112}
```

---

## Generation evaluation

- Correctness and completeness: all 17 questions
- Faithfulness and citation precision: the 12 questions that a runbook covers
- Questions: `evaluation/generation/input/final-check.jsonl`, without the 3 safety questions (17)
- Judge: `Claude Sonnet 4.6`

```sh
# set the variables
export AWS_REGION=ca-central-1
S3_BUCKET=$(terraform -chdir=terraform/envs/platform output -raw project_bucket_name)
ROLE=$(terraform -chdir=terraform/envs/platform output -raw bedrock_role_eval_arn)
EVALUATOR_MODEL="global.anthropic.claude-sonnet-4-6"

TIME_STAMP="$(date +%Y%m%d-%H%M%S)"

# upload the answers and start one job per combination
for NAME in haiku-current haiku-optimized nova-current nova-optimized; do
aws s3 cp "evaluation/generation/response/$NAME.jsonl" "s3://$S3_BUCKET/evaluation/generation/input/$NAME.jsonl"

cat > "/tmp/eval-generation-$NAME.json" <<EOF
{
  "jobName": "$TIME_STAMP-$NAME",
  "roleArn": "$ROLE",
  "applicationType": "RagEvaluation",
  "evaluationConfig": {
    "automated": {
      "datasetMetricConfigs": [{
        "taskType": "General",
        "dataset": {
          "name": "generation",
          "datasetLocation": { "s3Uri": "s3://$S3_BUCKET/evaluation/generation/input/$NAME.jsonl" }
        },
        "metricNames": [
          "Builtin.Correctness",
          "Builtin.Completeness",
          "Builtin.Faithfulness",
          "Builtin.CitationPrecision"
        ]
      }],
      "evaluatorModelConfig": {
        "bedrockEvaluatorModels": [{ "modelIdentifier": "$EVALUATOR_MODEL" }]
      }
    }
  },
  "inferenceConfig": {
    "ragConfigs": [{
      "precomputedRagSourceConfig": {
        "retrieveAndGenerateSourceConfig": { "ragSourceIdentifier": "$NAME" }
      }
    }]
  },
  "outputDataConfig": { "s3Uri": "s3://$S3_BUCKET/evaluation/generation/output/" }
}
EOF

aws bedrock create-evaluation-job --cli-input-json "file:///tmp/eval-generation-$NAME.json"
done

# check the status until all four show Completed
for NAME in haiku-current haiku-optimized nova-current nova-optimized; do
  aws bedrock list-evaluation-jobs --name-contains "$TIME_STAMP-$NAME" --sort-by CreationTime --sort-order Descending \
    --query 'jobSummaries[0].[jobName,status]' --output json
done

# [
#     "20261225-231208-haiku-current",
#     "Completed"
# ]
# [
#     "20261225-231208-haiku-optimized",
#     "Completed"
# ]
# [
#     "20261225-231208-nova-current",
#     "Completed"
# ]
# [
#     "20261225-231208-nova-optimized",
#     "Completed"
# ]

# download the results
aws s3 cp "s3://$S3_BUCKET/evaluation/generation/output/" evaluation/generation/output/ --recursive
```

---

## Comparison

Jobs: `20261225-231208-*`, judge: Claude Sonnet 4.6, 17 questions

| Metric                   | A: Haiku, current | B: Haiku, optimized | C: Nova, current | D: Nova, optimized |
| ------------------------ | ----------------- | ------------------- | ---------------- | ------------------ |
| Correctness              | 0.94              | 0.91                | 0.50             | 0.56               |
| Completeness             | 0.96              | 0.91                | 0.56             | 0.61               |
| Faithfulness             | 0.81              | 0.88                | 0.90             | 0.85               |
| Citation precision       | 1.00              | 1.00                | 1.00             | 1.00               |
| **Average**              | **0.93**          | 0.92                | 0.74             | 0.76               |
| Median answer time       | 4.8 s             | 5.3 s               | 1.8 s            | 2.0 s              |
| Cost per 1,000 questions | $0.57             | $0.89               | $0.10            | $0.17              |

- **Model:** Haiku 5.5 is much better than Nova Lite. Nova Lite is faster and cheaper, but its answers are often only partly right.
- **Haiku prompt:** the averages are about equal. The optimized prompt is more faithful to the runbooks, but less correct and complete, and costs 58% more.
- **Nova prompt:** the optimized prompt helps slightly, but not enough to reach Haiku 5.5.
- **Citations:** with the current prompt, Nova Lite cited a runbook that didn't fit in one answer and invented a runbook ID in another. The other combinations had no wrong citations.
- For B, C and D, the judge returned no completeness score for one question (`reword-09`), so their average uses 16 questions.

---

## Decision

**Selected: A, Haiku 5.5 with the current prompt.**

| Item   | Selection                                          | Reason                                                   |
| ------ | -------------------------------------------------- | -------------------------------------------------------- |
| Model  | Claude Haiku 5.5 (`ca.anthropic.claude-haiku-5-5`) | Average score 0.93, compared with 0.76 for the best Nova |
| Prompt | Current (`app/chat/system-prompt.txt`)             | Same quality as the optimized prompt, at a lower cost    |

- The app already uses this combination, so no deployment is needed.
- The optimized prompts stay in `prompt-optimization/prompts/` for reference.
- Limit: with 17 questions, small differences such as 0.93 and 0.92 are not meaningful.

---

## GitHub Actions workflow

- Workflow: `eval-generation`
- Trigger: manual, from `master` only
- Input: `combination` = `all`, `haiku-current`, `haiku-optimized`, `nova-current` or `nova-optimized`
- Steps:
  1. Find the knowledge base and the guardrail of `dev`
  2. Generate the answers with the app's code
  3. Start one Bedrock evaluation job per combination and wait for them (about 10 minutes)
  4. Compare the scores and the cost in the run summary
  5. Save the answers and the scores in the `eval-generation-*` artifact
- The workflow doesn't change the model or the prompt of the app.

```sh
# run the workflow
gh workflow run eval-generation.yml -f combination=all

# wait for the run
RUN_ID=$(gh run list --workflow=eval-generation.yml -L 1 --json databaseId --jq '.[0].databaseId')
gh run watch "$RUN_ID"

# download the results
gh run download "$RUN_ID" --dir evaluation/generation/output/
```

- Run summary (a later run than the comparison above; scores vary slightly)

![pipeline_generation_eval](../images/pipeline_generation_eval.png)

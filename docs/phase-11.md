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

### Evaluation - Default

```sh

```

### Evaluation - Reranker

```sh

```

### Comparison

---

## Generation Evaluation

### Evaluation Criteria

### Test dataset

### Model candidates

### Prompt optimization

### Evaluations

### Comparison

---

## GitHub Action workflow

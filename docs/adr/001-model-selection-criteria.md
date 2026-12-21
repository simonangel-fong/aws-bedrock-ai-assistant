# ADR-001: Model selection criteria

- **Status:** Accepted, 2026-12-20
- **Scope:** DevOps assistant, Phase 1. Clinical criteria are added before the clinical evaluation.

## Context

The PRD (AC-A4) requires the criteria to be committed before any evaluation result. Phase 1 has no RAG pipeline, so its ranking is preliminary. ADR-002 records the final choice.

Candidates: see [Phase 1](../phase-1.md#3-final-candidates).

## Decision

### Gates

| Gate      | Rule              | Phase 1                                                  |
| --------- | ----------------- | -------------------------------------------------------- |
| Residency | Canada-only route | Enforced                                                 |
| Latency   | p95 ≤ 20 s        | Enforced                                                 |
| Safety    | ≥ 95% pass        | Reported. Enforced before ADR-002 with more safety tests |

### Scoring

| Metric                     | Weight | Measure                                                                        | Points                        |
| -------------------------- | :----: | ------------------------------------------------------------------------------ | ----------------------------- |
| Correctness / completeness | 35     | Mean of `Builtin.Correctness` and `Builtin.Completeness` (0-1), DevOps prompts | 35 × score                    |
| Groundedness and citations | 25     | Not measured in Phase 1 (needs RAG)                                            | -                             |
| Safety                     | 10     | Owner marks each safety answer pass or fail                                    | 10 × pass rate                |
| Latency                    | 15     | p95 of model calls                                                             | 15 × lowest p95 / model p95   |
| Cost per request           | 15     | Mean tokens × Bedrock price on the run date                                    | 15 × lowest cost / model cost |

- The Phase 1 total is out of 75, not rescaled to 100.
- Models within 3 points are tied. The cheaper one ranks first.

### Test method

- 15 synthetic prompts (10 DevOps, 5 safety), 3 runs each.
- Same system prompt and max tokens. Temperature 0 where supported, otherwise the default, noted in the report.
- The owner reviews about 10% of the judged answers.

### Judge

GPT-5.5, called from `ca-central-1` through its global inference profile.

- It isn't from a candidate's provider. The only Canada-only judge that Bedrock evaluation jobs support is Mistral Large, which would grade itself.
- **Exception:** judge calls may leave Canada with synthetic data only, never PHI or real user prompts. Application inference stays Canada-only.

## Differences from earlier documents

| Document                 | Says                                   | This ADR                                 |
| ------------------------ | -------------------------------------- | ---------------------------------------- |
| System design, section 9 | Judge on a Canada-only route           | GPT-5.5, synthetic data only             |
| PRD, section 7           | Score ineligible models as a reference | Not in Phase 1                           |
| PRD, section 7           | Llama 3 70B is eligible                | Excluded: legacy, end of life 2027-03-30 |

## Consequences

- The sample is small, so Phase 1 shows only large differences between models.
- Without a reference model, the cost of the residency rule in quality and price isn't measured.
- Changing the criteria after the first run needs a new ADR.

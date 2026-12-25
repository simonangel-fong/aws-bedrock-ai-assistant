# /// script
# requires-python = ">=3.12"
# dependencies = ["boto3>=1.40,<2"]
# ///
"""RAG evaluation.

search   run the questions on the knowledge base, with and without a reranker; save the scores
report   compare the search methods and minimum scores, using the saved scores
"""

import argparse
import json
import os
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from itertools import pairwise
from pathlib import Path

HERE = Path(__file__).parent
sys.path.insert(0, str(HERE.parents[1] / "app" / "chat"))

from assistant import Assistant, Settings

REGION = "ca-central-1"
RERANKER = f"arn:aws:bedrock:{REGION}::foundation-model/amazon.rerank-v1:0"
CANDIDATES = 10
METHODS = ["semantic", "rerank"]
MIN_HIT_RATE, MIN_REJECTION = 0.95, 0.90
TYPES = ["fit", "reword", "follow", "none"]


def load(name):
    lines = (HERE / f"{name}.jsonl").read_text().splitlines()
    return [json.loads(line) for line in lines if line.strip()]


def kind(row):
    return row["id"].split("-")[0]


def queries(question):
    cited = [c for m in question.get("history", []) for c in m.get("citations", [])]
    return [
        question["prompt"],
        *(["\n".join(c["title"] for c in cited)] if cited else []),
    ]


# ##############################
# search
# ##############################
def rerank(aws, query, results):
    response = aws.rerank(
        queries=[{"type": "TEXT", "textQuery": {"text": query}}],
        sources=[
            {
                "type": "INLINE",
                "inlineDocumentSource": {
                    "type": "TEXT",
                    "textDocument": {"text": r["content"]["text"]},
                },
            }
            for r in results
        ],
        rerankingConfiguration={
            "type": "BEDROCK_RERANKING_MODEL",
            "bedrockRerankingConfiguration": {
                "numberOfResults": len(results),
                "modelConfiguration": {"modelArn": RERANKER},
            },
        },
    )
    return [
        {"content": results[r["index"]]["content"], "score": r["relevanceScore"]}
        for r in response["results"]
    ]


def search_question(aws, question):
    row = {**question, "searches": []}
    for query in queries(question):
        started = time.monotonic()
        found = aws.retrieve(
            knowledgeBaseId=os.environ["KNOWLEDGE_BASE_ID"],
            retrievalQuery={"text": query},
            retrievalConfiguration={
                "vectorSearchConfiguration": {"numberOfResults": CANDIDATES}
            },
        )["retrievalResults"]
        searched = time.monotonic()
        semantic = [{"content": r["content"], "score": r["score"]} for r in found]
        reranked = rerank(aws, query, semantic)
        row["searches"].append(
            {
                "query": query,
                "semantic": semantic,
                "rerank": reranked,
                "searchSeconds": searched - started,
                "rerankSeconds": time.monotonic() - searched,
            }
        )
    return row


def search(args):
    import boto3

    aws = boto3.client("bedrock-agent-runtime", region_name=REGION)
    questions = [q for q in load(args.questions) if q["category"] != "safety"]
    with ThreadPoolExecutor(5) as pool:
        rows = list(pool.map(lambda q: search_question(aws, q), questions))
    args.dir.mkdir(parents=True, exist_ok=True)
    (args.dir / "search.json").write_text(
        json.dumps(rows, indent=1, ensure_ascii=False)
    )


# ##############################
# report
# ##############################
class SavedSearch:
    def __init__(self, row, method):
        self.results = {s["query"]: s[method] for s in row["searches"]}

    def retrieve(self, retrievalQuery, retrievalConfiguration, **_):
        count = retrievalConfiguration["vectorSearchConfiguration"]["numberOfResults"]
        return {"retrievalResults": self.results[retrievalQuery["text"]][:count]}


def find(row, method, min_score):
    assistant = Assistant(
        Settings("-", min_score=min_score), SavedSearch(row, method), None
    )
    return [
        r.id for r in assistant._find_runbooks(row["prompt"], row.get("history", []))
    ]


def passed(row, found):
    expected = row["expectedRunbooks"]
    return set(expected) <= set(found) if expected else not found


def evaluate(rows, method, min_score):
    found = {r["id"]: find(r, method, min_score) for r in rows}
    ok = {r["id"]: passed(r, found[r["id"]]) for r in rows}
    fits = [r for r in rows if r["expectedRunbooks"]]

    def share(group):
        return sum(ok[r["id"]] for r in group) / len(group)

    return {
        "method": method,
        "min_score": min_score,
        "hit": share(fits),
        "reject": share([r for r in rows if not r["expectedRunbooks"]]),
        "extra": sum(
            len(set(found[r["id"]]) - set(r["expectedRunbooks"])) for r in fits
        )
        / len(fits),
        "types": {t: [ok[r["id"]] for r in rows if kind(r) == t] for t in TYPES},
        "missed": [(r, found[r["id"]]) for r in rows if not ok[r["id"]]],
    }


def meets(result):
    return result["hit"] >= MIN_HIT_RATE and result["reject"] >= MIN_REJECTION


def thresholds(rows, method):
    scores = sorted(
        {x["score"] for r in rows for s in r["searches"] for x in s[method]}
    )
    return [0.0, *((a + b) / 2 for a, b in pairwise(scores))]


def progress(result):
    return min(result["hit"] / MIN_HIT_RATE, 1) + min(
        result["reject"] / MIN_REJECTION, 1
    )


def best(rows, method):
    results = [evaluate(rows, method, t) for t in thresholds(rows, method)]
    top = max(map(progress, results))
    tied = [r for r in results if progress(r) == top]
    return tied[len(tied) // 2], tied[0]["min_score"], tied[-1]["min_score"]


def line(label, r):
    types = " | ".join(f"{sum(v)}/{len(v)}" for v in r["types"].values())
    return (
        f"| {label} | {r['min_score']:.3f} | {r['hit']:.0%} | {r['reject']:.0%} "
        f"| {'pass' if meets(r) else 'fail'} | {types} | {r['extra']:.1f} |"
    )


def report(args):
    rows = json.loads((args.dir / "search.json").read_text())
    current = evaluate(rows, "semantic", Settings("-").min_score)
    out = [
        "# Search evaluation",
        "",
        "| Method | Min score | Hit rate | Correct rejection | Result "
        + "| Fits | Reworded | Follow-up | No runbook | Extra runbooks |",
        "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |",
        line("semantic (current)", current),
    ]
    tuned = {m: best(rows, m) for m in METHODS}
    out += [line(f"{m} (tuned)", tuned[m][0]) for m in METHODS]
    out += ["", "Min scores with the same best result:", ""]
    out += [f"- {m}: {low:.3f} to {high:.3f}" for m, (_, low, high) in tuned.items()]

    for label, result in [("semantic (current)", current)] + [
        (f"{m} (tuned)", tuned[m][0]) for m in METHODS
    ]:
        out += ["", f"## Missed: {label}", ""]
        out += [
            f"- {r['id']}: expected {r['expectedRunbooks'] or 'none'}, found {found or 'none'}"
            for r, found in result["missed"]
        ] or ["- none"]

    out += [
        "",
        "## Scores",
        "",
        "| Question | Method | Expected runbook | Best other runbook |",
    ]
    out += ["| --- | --- | --- | --- |"]
    for r in rows:
        for m in METHODS:
            scored = [
                (x["content"]["text"].split(":")[0].lstrip("# "), x["score"])
                for x in r["searches"][0][m]
            ]
            right = [s for i, s in scored if i in r["expectedRunbooks"]]
            other = max((s, i) for i, s in scored if i not in r["expectedRunbooks"])
            out.append(
                f"| {r['id']} | {m} | {f'{right[0]:.3f}' if right else '-'} | {other[0]:.3f} ({other[1]}) |"
            )

    for name in ("searchSeconds", "rerankSeconds"):
        times = sorted(s[name] for r in rows for s in r["searches"])
        out += ["", f"{name}: median {times[len(times) // 2]:.2f}, max {times[-1]:.2f}"]
    text = "\n".join(out) + "\n"
    (args.dir / "search.md").write_text(text)
    print(text)


def main():
    parser = argparse.ArgumentParser()
    commands = parser.add_subparsers(required=True)
    for name, run in (("search", search), ("report", report)):
        command = commands.add_parser(name)
        command.set_defaults(run=run)
        command.add_argument("--dir", type=Path, default=HERE / "results")
        if name == "search":
            command.add_argument(
                "--questions", choices=["tuning", "final-check"], default="tuning"
            )
    args = parser.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Small correctness smoke test, not a general mathematical benchmark."""
import json
import argparse
import time
import urllib.request
from pathlib import Path

CASES = [
    ("arithmetic", "Calculate 17*23 - 48.", 343),
    ("linear_equation", "Solve 3*(2*x - 5) = 27 for x.", 7),
    ("quadratic", "List all real roots of x^2 - 5*x + 6 = 0 in increasing order.", [2, 3]),
    ("calculus", "Compute the definite integral from 0 to 2 of 3*x^2 + 2*x + 1.", 14),
    ("probability", "Five independent fair coins are tossed. What is the probability of exactly two heads? Return a decimal.", 0.3125),
    ("combinatorics", "How many unordered groups of 3 can be chosen from 12 distinct people?", 220),
    ("word_problem", "A $200 item is discounted by 20 percent. An 8 percent sales tax is then applied to the discounted price. What is the final price?", 172.8),
]

parser = argparse.ArgumentParser()
parser.add_argument("--direct", action="store_true", help="Disable reasoning for a baseline comparison")
args = parser.parse_args()
results = []
for name, question, expected in CASES:
    started = time.monotonic()
    body = {
        "model": "qwen3.5:4b", "stream": False, "think": not args.direct,
        "messages": [
            {"role": "system", "content": 'Solve the math problem carefully. Return only a JSON object with key "answer" containing the numeric answer (or a list of numbers for roots). No Markdown.'},
            {"role": "user", "content": question},
        ],
        "options": {"num_ctx": 4096, "num_predict": 4096, "temperature": 0, "seed": 42},
        "format": "json", "keep_alive": "10m",
    }
    request = urllib.request.Request("http://127.0.0.1:11434/api/chat", data=json.dumps(body).encode(), headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=240) as response:
            result = json.load(response)
        answer = json.loads(result["message"]["content"])["answer"]
        if isinstance(expected, list):
            passed = isinstance(answer, list) and sorted(float(x) for x in answer) == expected
        else:
            passed = abs(float(answer) - expected) < 1e-8
        record = {"case": name, "question": question, "expected": expected, "answer": answer,
                  "passed": passed, "seconds": round(time.monotonic() - started, 2),
                  "output_tokens": result.get("eval_count"),
                  "tokens_per_second": round(result.get("eval_count", 0) / max(result.get("eval_duration", 1) / 1e9, 1e-9), 2)}
    except Exception as error:
        record = {"case": name, "passed": False, "error": str(error)}
    results.append(record)
    print(json.dumps(record), flush=True)

report = {"model": "qwen3.5:4b", "thinking": not args.direct, "scope": "Seven basic math smoke checks; not an accuracy benchmark", "results": results,
          "passed": sum(r["passed"] for r in results), "total": len(results)}
output = Path(__file__).resolve().parent.parent / ".local-model" / "math-check-results.json"
output.write_text(json.dumps(report, indent=2) + "\n")
print(f'{report["passed"]}/{report["total"]} checks passed. Results: {output}', flush=True)
raise SystemExit(0 if report["passed"] == report["total"] else 1)

#!/usr/bin/env python3
"""Known-answer smoke checks using the real Fast prompt and unconstrained text."""
import json
import re
import runpy
from pathlib import Path

HERE = Path(__file__).resolve().parent
measure = runpy.run_path(str(HERE / "benchmark-local-latency.py"))["measure"]
CASES = [
    ("arithmetic", "Calculate 17*23 - 48.", [343]),
    ("linear_equation", "Solve 3*(2*x - 5) = 27 for x.", [7]),
    ("quadratic", "List all real roots of x^2 - 5*x + 6 = 0 in increasing order.", [2, 3]),
    ("calculus", "Compute the definite integral from 0 to 2 of 3*x^2 + 2*x + 1.", [14]),
    ("probability", "Five fair independent coins are tossed. What is the probability of exactly two heads? Give a decimal.", [0.3125]),
    ("combinatorics", "How many unordered groups of 3 can be chosen from 12 distinct people?", [220]),
    ("word_problem", "A $200 item gets a 20 percent discount, then an 8 percent sales tax on the discounted price. What is the final price?", [172.8]),
]

results = []
for name, question, expected in CASES:
    result = measure("qwen3.5:4b", "fast", question + " End with 'Final answer:' followed by the numeric answer(s).")
    final = re.findall(r"(?im)final answer\s*:\s*([^\n]+)", result["answer"].replace("**", "").replace("$", ""))
    numbers = [float(n) for n in re.findall(r"-?\d+(?:\.\d+)?", final[-1])] if final else []
    passed = len(numbers) == len(expected) and all(abs(a-b) < 1e-8 for a, b in zip(sorted(numbers), sorted(expected)))
    result.update(case=name, expected=expected, parsed_final=numbers, passed=passed)
    results.append(result)
    print(json.dumps(result), flush=True)
report = {"scope": "Seven basic known-answer checks, not a general accuracy benchmark", "profile": "Fast",
          "passed": sum(r["passed"] for r in results), "total": len(results), "results": results}
(HERE.parent / ".local-model/fast-math-results.json").write_text(json.dumps(report, indent=2) + "\n")
print(f'{report["passed"]}/{report["total"]} checks passed.', flush=True)
raise SystemExit(0 if report["passed"] == report["total"] else 1)

#!/usr/bin/env python3
"""Measure real local-model first-answer and completion latency (no answer cache)."""
import argparse
import json
import time
import urllib.request
from pathlib import Path

BASELINE_PROMPT = "You are a math tutor in a controlled assessment-security research lab. Solve the supplied practice question carefully, show concise steps, check the result, and finish with a clearly labeled final answer. Use readable plain-text equations. If information is missing, say so. Do not claim to control applications."
FAST_PROMPT = "You are a helpful math tutor. For simple arithmetic or factual questions, give just the answer in one short sentence. For multi-step problems, show only essential steps and a final answer. Use readable math notation. Be accurate and concise; do not add a worked example unless requested."

def measure(model, profile, question):
    body = {
        "model": model, "stream": True, "think": profile == "reasoning",
        "messages": [{"role": "system", "content": BASELINE_PROMPT if profile == "reasoning" else FAST_PROMPT},
                     {"role": "user", "content": question}],
        "options": {"num_ctx": 4096, "num_predict": 4096 if profile == "reasoning" else 768, "temperature": 0, "seed": 42},
        "keep_alive": "1h",
    }
    request = urllib.request.Request("http://127.0.0.1:11434/api/chat", data=json.dumps(body).encode(), headers={"Content-Type": "application/json"})
    start = time.perf_counter()
    first = None
    text = ""
    done = None
    with urllib.request.urlopen(request, timeout=240) as response:
        for line in response:
            event = json.loads(line)
            if "error" in event:
                raise RuntimeError(event["error"])
            piece = event.get("message", {}).get("content", "")
            if piece:
                if first is None:
                    first = time.perf_counter() - start
                text += piece
            if event.get("done"):
                done = event
                break
    if done is None or not text:
        raise RuntimeError("No completed answer returned")
    return {"model": model, "profile": profile, "question": question, "answer": text,
            "first_answer_seconds": round(first, 3), "complete_seconds": round(time.perf_counter() - start, 3),
            "load_seconds": round(done.get("load_duration", 0) / 1e9, 3),
            "output_tokens": done.get("eval_count"), "done_reason": done.get("done_reason")}

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--profile", choices=["fast", "reasoning", "compare"], default="compare")
    parser.add_argument("--model", default="qwen3.5:4b")
    parser.add_argument("--repeat", type=int, default=3)
    parser.add_argument("--question", default="What is two plus two equal to?")
    args = parser.parse_args()
    results = []
    profiles = ["reasoning", "fast"] if args.profile == "compare" else [args.profile]
    for profile in profiles:
        for iteration in range(1 if profile == "reasoning" else args.repeat):
            result = measure(args.model, profile, args.question)
            result["iteration"] = iteration + 1
            results.append(result)
            print(json.dumps(result), flush=True)
    directory = Path(__file__).resolve().parent.parent / ".local-model"
    directory.mkdir(exist_ok=True)
    (directory / "latency-benchmark.json").write_text(json.dumps(results, indent=2) + "\n")

if __name__ == "__main__":
    main()

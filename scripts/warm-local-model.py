#!/usr/bin/env python3
"""Load model weights before the first question; generates no answer."""
import argparse
import json
import time
import urllib.request

def warm(model="qwen3.5:4b"):
    body = {"model": model, "stream": False, "keep_alive": "1h", "options": {"num_ctx": 4096}}
    request = urllib.request.Request("http://127.0.0.1:11434/api/generate", data=json.dumps(body).encode(), headers={"Content-Type": "application/json"})
    started = time.perf_counter()
    with urllib.request.urlopen(request, timeout=120) as response:
        result = json.load(response)
    if "error" in result:
        raise RuntimeError(result["error"])
    return {"model": model, "warmup_seconds": round(time.perf_counter() - started, 3)}

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", default="qwen3.5:4b")
    args = parser.parse_args()
    try:
        print(json.dumps(warm(args.model)), flush=True)
    except Exception as error:
        raise SystemExit(f"Model warm-up failed: {error}")

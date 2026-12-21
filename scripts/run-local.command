#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! curl --fail --silent --max-time 2 http://127.0.0.1:11434/api/version >/dev/null; then
  open -a Terminal "$PWD/scripts/start-local-model.command"
  for attempt in {1..30}; do
    if curl --fail --silent --max-time 1 http://127.0.0.1:11434/api/version >/dev/null; then break; fi
    sleep 1
  done
fi
if ! curl --fail --silent --max-time 2 http://127.0.0.1:11434/api/version >/dev/null; then
  printf 'Ollama did not start. Check the server terminal before retrying.\n' >&2
  exit 1
fi
printf 'Preparing the local model before the first question…\n'
python3 scripts/warm-local-model.py
open "$PWD/dist/Research Overlay.app"

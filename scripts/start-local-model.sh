#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export OLLAMA_HOST=127.0.0.1:11434
export OLLAMA_MODELS="$PWD/.local-model/models"
export OLLAMA_CONTEXT_LENGTH=4096
export OLLAMA_MAX_LOADED_MODELS=1
export OLLAMA_NUM_PARALLEL=1
export OLLAMA_NO_CLOUD=1
export OLLAMA_KEEP_ALIVE=1h
runner="$PWD/.local-model/runtime/ollama"
if [ ! -x "$runner" ]; then
  printf 'Local runner is missing from .local-model/runtime.\n' >&2
  exit 1
fi
if curl --fail --silent --max-time 2 http://127.0.0.1:11434/api/version >/dev/null; then
  printf 'Ollama is already listening at 127.0.0.1:11434.\n'
  exit 0
fi
printf 'Starting local model server. Keep this window open; press Control-C to stop.\n'
exec "$runner" serve

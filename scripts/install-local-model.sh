#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "$(uname -s)" != Darwin ]; then
  printf 'This installer supports macOS only.\n' >&2
  exit 1
fi
mkdir -p .local-model/runtime .local-model/models .local-model/logs
runner="$PWD/.local-model/runtime/ollama"
if [ ! -x "$runner" ]; then
  curl --fail --location --retry 3 \
    https://github.com/ollama/ollama/releases/download/v0.40.21/ollama-darwin.tgz \
    -o .local-model/ollama-darwin.tgz
  tar -xzf .local-model/ollama-darwin.tgz -C .local-model/runtime
fi
export OLLAMA_HOST=127.0.0.1:11434
export OLLAMA_MODELS="$PWD/.local-model/models"
export OLLAMA_CONTEXT_LENGTH=4096
export OLLAMA_NO_CLOUD=1
export OLLAMA_MAX_LOADED_MODELS=1
export OLLAMA_NUM_PARALLEL=1
install_server_pid=""
cleanup() {
  if [ -n "$install_server_pid" ]; then
    kill "$install_server_pid" 2>/dev/null || true
    wait "$install_server_pid" 2>/dev/null || true
  fi
}
trap cleanup EXIT
if ! curl --fail --silent --max-time 2 http://127.0.0.1:11434/api/version >/dev/null; then
  "$runner" serve > .local-model/logs/install-server.log 2>&1 &
  install_server_pid=$!
  for attempt in {1..60}; do
    if curl --fail --silent --max-time 1 http://127.0.0.1:11434/api/version >/dev/null; then break; fi
    sleep 1
  done
fi
curl --fail --silent --max-time 3 http://127.0.0.1:11434/api/version >/dev/null
"$runner" pull qwen3.5:4b
printf '\nInstalled. Next: bash scripts/build-app.sh, then open scripts/run-local.command\n'

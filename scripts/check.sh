#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Keep the mandatory suite independent of model servers, credentials and downloads.
unset RUN_LOCAL_LATENCY_CHECK ANSWER_PREVIEW_PATH LOCAL_LATENCY_REPORT
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache"

git diff --check
for script in scripts/*.sh scripts/*.command; do
  bash -n "$script"
done
python3 - <<'PY'
import ast
from pathlib import Path
for script in sorted(Path("scripts").glob("*.py")):
    ast.parse(script.read_text(), filename=str(script))
    print(f"Python syntax OK: {script}")
PY
plutil -lint scripts/Info.plist
swift test --disable-sandbox --build-system native --cache-path "$PWD/.build/cache"
bash scripts/build-app.sh
codesign --verify --strict "dist/Research Overlay.app"
plutil -lint "dist/Research Overlay.app/Contents/Info.plist"


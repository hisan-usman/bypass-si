#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache"
swift build --disable-sandbox --build-system native -c release --cache-path "$PWD/.build/cache" --scratch-path "$PWD/.build"
app="$PWD/dist/Research Overlay.app"
mkdir -p "$app/Contents/MacOS"
cp .build/release/ResearchOverlay "$app/Contents/MacOS/ResearchOverlay"
cp scripts/Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
printf 'Built: %s\n' "$app"

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export ORCA_BACKGROUND_LAUNCH=1
mkdir -p .build
swift build -j 3
scripts/test.sh
node --test tests/browser-sleep.test.mjs
python3 -B scripts/exercise.py
for locale in en zh; do
  .build/debug/DeskLeaf -DeskLeafLanguage "$locale" --render "$PWD/.build/previews/$locale"
done
if [[ -n "${DESKLEAF_CHROME_FOR_TESTING:-}" ]]; then scripts/check-browser.sh; fi
echo "DeskLeaf checks passed. No live windows were moved."

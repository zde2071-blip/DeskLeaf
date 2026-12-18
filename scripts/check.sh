#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export ORCA_BACKGROUND_LAUNCH=1
ORCA_CLI_PATH="${ORCA_CLI_PATH:-}"
mkdir -p .build
swift build -j 3
scripts/test.sh
node --test Integrations/Orca/worker.test.mjs
python3 -B scripts/exercise.py
for locale in en zh; do
  .build/debug/DeskLeaf -DeskLeafLanguage "$locale" --render "$PWD/.build/previews/$locale"
done
if [[ -n "$ORCA_CLI_PATH" && -x "$ORCA_CLI_PATH" ]]; then
  "$ORCA_CLI_PATH" plugin validate Integrations/Orca
  "$ORCA_CLI_PATH" plugin check Integrations/Orca
  "$ORCA_CLI_PATH" plugin test Integrations/Orca
else
  echo "Optional Orca host validation skipped. Set ORCA_CLI_PATH to an Orca CLI to include it."
fi
echo "DeskLeaf checks passed. No live windows were moved."

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export ORCA_BACKGROUND_LAUNCH=1
: "${DESKLEAF_CHROME_FOR_TESTING:?Set the absolute path to a Google Chrome for Testing executable.}"
mkdir -p .build/browser-lab
if [[ -z "${DESKLEAF_NATIVE_PATH:-}" ]]; then swift build -j 3 --product deskleafctl; fi
swiftc -parse-as-library -package-name BrowserVerification scripts/BrowserSleepProbe.swift \
    Sources/LeafCore/{Pages,SceneGeometry,LibraryFile,TabSleep}.swift -o .build/browser-lab/verify-sleep
node scripts/verify-browser.mjs

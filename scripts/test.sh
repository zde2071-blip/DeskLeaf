#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export ORCA_BACKGROUND_LAUNCH=1
developer="$(xcode-select --print-path)"
if [[ -d "$developer/Library/Developer/Frameworks/Testing.framework" && ! -d "$developer/Platforms/MacOSX.platform" ]]; then
  platform="$PWD/.build/CLT.platform"
  mkdir -p "$platform/Developer/Library"
  ln -sfn "$developer/Library/Developer/Frameworks" "$platform/Developer/Library/Frameworks"
  ln -sfn "$developer/Library/Developer/usr" "$platform/Developer/usr"
  export SWIFTPM_PLATFORM_PATH_MACOSX="$platform" SWIFTPM_PLATFORM_PATH_macosx="$platform"
fi
swift test -j 3 --disable-xctest "$@"

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export ORCA_BACKGROUND_LAUNCH=1
version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
mkdir -p .build
stage="$(mktemp -d "$PWD/.build/verify.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
(cd dist && shasum -a 256 -c SHA256SUMS)
ditto -x -k "dist/DeskLeaf-$version-macOS.zip" "$stage"
app="$stage/DeskLeaf.app"
codesign --verify --deep --strict "$app"
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$version"
for name in MacOS/DeskLeaf Helpers/deskleafctl; do
  file="$app/Contents/$name"
  xcrun lipo "$file" -verify_arch arm64 x86_64
  if LC_ALL=C grep -aFq "$HOME/" "$file"; then
    echo "Build contains an absolute home directory." >&2
    exit 1
  fi
done
"$app/Contents/MacOS/DeskLeaf" --doctor | grep -F "DeskLeaf $version"
cli="$app/Contents/Helpers/deskleafctl"
export DESKLEAF_TEST_HOME="$stage/empty"
test "$("$cli" list)" = "[]"
if "$cli" status >/dev/null 2>&1; then
  echo "Expected a stopped instance." >&2
  exit 1
fi
test "$(plutil -extract version raw -o - "$app/Contents/Resources/Browser/manifest.json")" = "$version"
for name in manifest.json worker.js tab-sleep.js; do
  cmp "Resources/Browser/$name" "$app/Contents/Resources/Browser/$name"
done
node --input-type=module --check < "$app/Contents/Resources/Browser/worker.js"
node --input-type=module --check < "$app/Contents/Resources/Browser/tab-sleep.js"
echo "Verified extracted app, CLI and browser resources for $version."

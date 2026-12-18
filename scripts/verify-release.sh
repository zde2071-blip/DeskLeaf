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
ditto -x -k "dist/DeskLeaf-$version-Orca.zip" "$stage"
app="$stage/DeskLeaf.app"
codesign --verify --deep --strict "$app"
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$version"
test "$(plutil -extract version raw -o - "$stage/Orca/orca-plugin.json")" = "$version"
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
node --check "$stage/Orca/main.mjs"
for name in main.mjs panel.tsx orca-plugin.json; do
  cmp "Integrations/Orca/$name" "$stage/Orca/$name"
done
echo "Verified both extracted packages for $version."

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export ORCA_BACKGROUND_LAUNCH=1
version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
identifier="$(plutil -extract CFBundleIdentifier raw Resources/Info.plist)"
name="DeskLeaf-$version-macOS"
mkdir -p .build dist
staging="$(mktemp -d "$PWD/.build/pack.XXXXXXXX")"
trap 'rm -rf "$staging"' EXIT
app="$staging/DeskLeaf.app"
contents="$app/Contents"
resources="$contents/Resources"
mkdir -p "$contents/MacOS" "$contents/Helpers" "$resources/zh-Hans.lproj" "$resources/en.lproj"
cp Resources/Info.plist "$contents/Info.plist"
cp Resources/InfoPlist.zh-Hans.strings "$resources/zh-Hans.lproj/InfoPlist.strings"
printf '"CFBundleDisplayName" = "DeskLeaf";\n' > "$resources/en.lproj/InfoPlist.strings"
cp LICENSE NOTICE.md "$resources/"
plutil -lint "$contents/Info.plist" "$resources/"*.lproj/InfoPlist.strings
swift scripts/icon.swift "$staging/DeskLeaf.iconset"
iconutil -c icns "$staging/DeskLeaf.iconset" -o "$resources/DeskLeaf.icns"

build_slice() {
  local arch="$1" triple="$1-apple-macosx14.0" directory
  swift build -c release -j 3 --triple "$triple" \
    -Xswiftc -file-prefix-map -Xswiftc "$PWD=." -Xswiftc -gnone
  directory="$(swift build -c release --triple "$triple" --show-bin-path)"
  for binary in DeskLeaf deskleafctl; do
    cp "$directory/$binary" "$staging/$binary-$arch"
    xcrun strip -S -x "$staging/$binary-$arch"
  done
}

build_slice arm64
build_slice x86_64
for binary in MacOS/DeskLeaf Helpers/deskleafctl; do
  executable="$(basename "$binary")"
  xcrun lipo -create "$staging/$executable-arm64" "$staging/$executable-x86_64" -output "$contents/$binary"
  xcrun lipo "$contents/$binary" -verify_arch arm64 x86_64
  chmod 755 "$contents/$binary"
done
codesign --force --sign - --identifier "$identifier.ctl" "$contents/Helpers/deskleafctl"
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app"
"$contents/MacOS/DeskLeaf" --doctor
"$contents/Helpers/deskleafctl" --help > /dev/null
ditto -c -k --keepParent --norsrc --noextattr --noqtn "$app" "$staging/$name.zip"
mkdir "$staging/Orca"
cp Integrations/Orca/{main.mjs,orca-plugin.json,panel.tsx} "$staging/Orca/"
cp LICENSE "$staging/Orca/"
if [[ -f Integrations/Orca/README.md ]]; then cp Integrations/Orca/README.md "$staging/Orca/"; fi
ditto -c -k --keepParent --norsrc --noextattr --noqtn "$staging/Orca" "$staging/DeskLeaf-$version-Orca.zip"
if [[ -e dist/DeskLeaf.app ]]; then mv dist/DeskLeaf.app "$staging/previous.app"; fi
mv "$app" "$staging/"*.zip dist/
(cd dist && shasum -a 256 "$name.zip" "DeskLeaf-$version-Orca.zip" > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
echo "Built $name in dist/ (ad hoc signature, no notarization)."

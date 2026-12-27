#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=build/ProxyBridge.app
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
if [[ ${GITHUB_REF_TYPE:-} == tag && $GITHUB_REF_NAME != "v$version" ]]; then exit 1; fi
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p dist
ditto --norsrc --noextattr "$app" "$stage/ProxyBridge.app"
codesign --verify --strict --deep "$stage/ProxyBridge.app"
ln -s /Applications "$stage/Applications"
file="ProxyBridge-$version-$(uname -m).dmg"
hdiutil create -ov -volname ProxyBridge -srcfolder "$stage" -format UDZO "dist/$file"
cd dist
hdiutil verify "$file"
shasum -a 256 "$file" > "$file.sha256"
shasum -a 256 -c "$file.sha256"

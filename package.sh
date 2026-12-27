#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="build/Terminal Proxy.app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
if [[ ${GITHUB_REF_TYPE:-} == tag && $GITHUB_REF_NAME != "v$version" ]]; then exit 1; fi
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p dist
ditto --norsrc --noextattr "$app" "$stage/Terminal Proxy.app"
codesign --verify --strict --deep "$stage/Terminal Proxy.app"
ln -s /Applications "$stage/Applications"
file="terminal-proxy-$version-$(uname -m).dmg"
hdiutil create -ov -volname "Terminal Proxy" -srcfolder "$stage" -format UDZO "dist/$file"
cd dist
hdiutil verify "$file"
shasum -a 256 "$file" > "$file.sha256"
shasum -a 256 -c "$file.sha256"

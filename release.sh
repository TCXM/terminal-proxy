#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
repo=TCXM/terminal-proxy
account=TCXM.terminal-proxy
[[ $(uname -m) == arm64 ]]
make test dmg
plist="build/Terminal Proxy.app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
tag=v$version
[[ $(git rev-parse HEAD) == "$(git rev-parse "$tag^{commit}")" ]]
[[ -z $(git status --porcelain) ]]
[[ $(build/sparkle/bin/generate_keys --account "$account" -p) == "$(plutil -extract SUPublicEDKey raw "$plist")" ]]
out=$(mktemp -d "$PWD/build/release.XXXXXX")
cp "dist/terminal-proxy-$version-arm64.dmg"{,.sha256} "$out/"
build/sparkle/bin/generate_appcast --account "$account" --maximum-deltas 0 \
  --download-url-prefix "https://github.com/$repo/releases/download/$tag/" "$out"
grep -q 'sparkle:edSignature=' "$out/appcast.xml"
gh release create "$tag" "$out"/*.dmg "$out"/*.sha256 "$out/appcast.xml" \
  --repo "$repo" --verify-tag --title "Terminal Proxy $version" --notes-file "${1:?release notes path required}"

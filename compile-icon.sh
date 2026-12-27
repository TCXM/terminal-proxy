#!/bin/bash
# Stage output separately. Never replace the installed app on compiler failure.
set -eu
cd "$(dirname "$0")"
tool=$(xcrun --find actool)
mkdir -p build
out=$(mktemp -d "$PWD/build/native-icon.XXXXXX")
"$tool" --compile "$out" --platform macosx --target-device mac \
  --minimum-deployment-target 26.0 --app-icon ProxyBridge \
  --output-partial-info-plist "$out/partial.plist" \
  --warnings --errors "$PWD/ProxyBridge.icon"
test -s "$out/Assets.car"
plutil -lint "$out/partial.plist"
echo "Compiled icon: $out"

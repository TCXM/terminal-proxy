#!/bin/bash
set -eu
export MACOSX_DEPLOYMENT_TARGET=13.0
cd "$(dirname "$0")"
bash sparkle.sh
bundle="$PWD/build/Terminal Proxy.app"
dir=$bundle/Contents
mkdir -p "$dir"/{MacOS,Library/LaunchAgents}
cp Agent.plist "$dir/Library/LaunchAgents/me.yuxiao.ProxyBridge.agent.plist"
cat > "$dir/Info.plist" <<'EOF'
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>me.yuxiao.ProxyBridge</string>
<key>CFBundleExecutable</key><string>terminal-proxy</string>
<key>CFBundleName</key><string>Terminal Proxy</string>
<key>CFBundleDisplayName</key><string>Terminal Proxy</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
<key>SUFeedURL</key><string>https://github.com/TCXM/terminal-proxy/releases/latest/download/appcast.xml</string>
<key>SUPublicEDKey</key><string>zxIyar29ByEu0h524b2bIqoap/WstkoQVyTUuyj2TsE=</string>
<key>SUEnableAutomaticChecks</key><true/>
<key>SUAutomaticallyUpdate</key><false/>
<key>SUScheduledCheckInterval</key><integer>86400</integer>
<key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
EOF
mkdir -p "$dir/Resources"
cp -R Resources/*.lproj "$dir/Resources/"
cp -X Resources/{ProxyBridge.icns,BridgeTemplate.png,BridgeTemplate@2x.png} "$dir/Resources/"
plutil -replace CFBundleIconFile -string ProxyBridge.icns "$dir/Info.plist"
clang -O2 -Wall -c Socket.c -o build/Socket.o
swiftc -swift-version 5 -O -import-objc-header Socket.h Shared.swift Routing.swift Agent.swift build/Socket.o -o "$dir/MacOS/ProxyBridgeAgent"
sign="${SIGN_ID:--}"
mkdir -p "$dir/Frameworks"
fw="$dir/Frameworks/Sparkle.framework"
ditto --noextattr build/sparkle/Sparkle.framework "$fw"
cp build/sparkle/LICENSE "$dir/Resources/Sparkle-LICENSE"
for item in "$fw"/Versions/B/{XPCServices/*.xpc,Autoupdate,Updater.app} "$fw"; do
  codesign --force -s "$sign" "$item"
done
swiftc -swift-version 5 -O -F "$dir/Frameworks" -framework Sparkle \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  Shared.swift App.swift About.swift -o "$dir/MacOS/terminal-proxy"
codesign --force -s "$sign" -i me.yuxiao.ProxyBridge.agent "$dir/MacOS/ProxyBridgeAgent"
codesign --force -s "$sign" "$bundle"
codesign --verify --deep --strict "$bundle"

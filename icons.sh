#!/bin/bash
set -eu
cd "$(dirname "$0")"
dir="build/Terminal Proxy.app/Contents"
mkdir -p "$dir/Resources"
mkdir -p build/ProxyBridge.iconset
swift MenuStudies.swift --install-a
"/Applications/Icon Composer.app/Contents/Executables/ictool" ProxyBridge.icon \
  --export-image --output-file build/Composer-D1.png --platform macOS \
  --rendition Dark --width 1024 --height 1024 --scale 1 --design-generation 27
swift InstallArtwork.swift
iconutil -c icns build/ProxyBridge.iconset -o "$dir/Resources/ProxyBridge.icns"
cp build/BridgeTemplate*.png "$dir/Resources/"
plutil -replace CFBundleIconFile -string ProxyBridge.icns "$dir/Info.plist"

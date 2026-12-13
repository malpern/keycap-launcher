#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Sign outside synced folders, where File Provider may add Finder metadata.
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
app="$stage/Keycap Launcher.app"
mkdir -p "$app/Contents/MacOS" build/swift-cache
cp -X macos/Info.plist "$app/Contents/Info.plist"
archs=(arm64 x86_64)
for arch in "${archs[@]}"; do
    xcrun swiftc -O -target "${arch}-apple-macos13.0" -module-cache-path build/swift-cache \
        macos/main.swift -o "build/launcher-${arch}"
done
lipo -create build/launcher-arm64 build/launcher-x86_64 -output "$app/Contents/MacOS/launcher"
identity="${SIGN_IDENTITY:--}"
codesign --force --options runtime --entitlements macos/Launcher.entitlements --sign "$identity" "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" build/Keycap-Launcher-macOS.zip

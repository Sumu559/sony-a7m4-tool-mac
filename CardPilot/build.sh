#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/CardPilot.app"
BIN="$APP/Contents/MacOS/CardPilot"

# 仅清理本脚本自己生成的构建产物
if [ -d "$APP" ]; then
    rm -rf "$APP"
fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

/usr/bin/swiftc -parse-as-library -O \
    -o "$BIN" \
    "$ROOT/main.swift" "$ROOT/AppModel.swift" "$ROOT/ContentView.swift"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
    <key>CFBundleExecutable</key><string>CardPilot</string>
    <key>CFBundleIdentifier</key><string>com.local.cardpilot</string>
    <key>CFBundleName</key><string>CardPilot</string>
    <key>CFBundleDisplayName</key><string>CardPilot</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>12.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>LSUIElement</key><false/>
</dict>
</plist>
PLIST

echo "构建完成：$APP"

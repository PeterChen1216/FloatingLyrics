#!/bin/bash
# 编译并打包成 build/FloatingLyrics.app
set -euo pipefail
cd "$(dirname "$0")"

APP="build/FloatingLyrics.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

swiftc -O -swift-version 5 Sources/*.swift -o "$APP/Contents/MacOS/FloatingLyrics"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>local.floatinglyrics</string>
    <key>CFBundleName</key><string>FloatingLyrics</string>
    <key>CFBundleExecutable</key><string>FloatingLyrics</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>读取“音乐”当前播放的歌曲和进度，用来显示同步歌词。</string>
</dict>
</plist>
EOF

codesign --force --sign - "$APP"
echo "已生成 $APP"

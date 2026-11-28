#!/bin/bash
# 编译并打包成 build/FloatingLyrics.app（仅支持 Apple 芯片的 Mac）
#
#   ./build.sh            编译
#   ./build.sh --package  编译后再压缩成 dist/FloatingLyrics-<版本>.zip
#
# 默认用临时签名。有 Developer ID 证书的话可以这样指定：
#   SIGN_IDENTITY="Developer ID Application: 你的名字 (TEAMID)" ./build.sh --package
set -euo pipefail
cd "$(dirname "$0")"

VERSION="0.1.0"
MIN_MACOS="13.0"
APP="build/FloatingLyrics.app"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

swiftc -O -swift-version 5 -target "arm64-apple-macos$MIN_MACOS" \
    Sources/*.swift -o "$APP/Contents/MacOS/FloatingLyrics"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>local.floatinglyrics</string>
    <key>CFBundleName</key><string>FloatingLyrics</string>
    <key>CFBundleExecutable</key><string>FloatingLyrics</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>读取“音乐”当前播放的歌曲和进度，用来显示同步歌词。</string>
</dict>
</plist>
EOF

if [ "$SIGN_IDENTITY" = "-" ]; then
    codesign --force --sign - "$APP"
else
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
fi
echo "已生成 $APP"

if [ "${1:-}" = "--package" ]; then
    ZIP="dist/FloatingLyrics-$VERSION.zip"
    mkdir -p dist
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
    echo "已生成 $ZIP"
    shasum -a 256 "$ZIP"
fi

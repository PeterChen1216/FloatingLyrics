#!/bin/bash
# 编译并打包成 build/FloatingLyrics.app（仅支持 Apple 芯片的 Mac）
#
#   ./build.sh             编译，临时签名，自己用
#   ./build.sh --package   编译后压缩成 dist/FloatingLyrics-<版本>.zip
#   ./build.sh --release   正式签名 + 苹果公证 + 压缩，用于发布
#
# --release 需要两样东西：
#   1. 钥匙串里有 Developer ID Application 证书（自动查找，也可以用 SIGN_IDENTITY 指定）
#   2. 用 notarytool 存好的公证凭据，默认名字是 FloatingLyrics-notary：
#        xcrun notarytool store-credentials "FloatingLyrics-notary" --apple-id <邮箱> --team-id <团队ID>
set -euo pipefail
cd "$(dirname "$0")"

VERSION="0.3.2"
MIN_MACOS="13.0"
APP="build/FloatingLyrics.app"
ZIP="dist/FloatingLyrics-$VERSION.zip"
MODE="${1:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-FloatingLyrics-notary}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

if [ "$MODE" = "--release" ] && [ "$SIGN_IDENTITY" = "-" ]; then
    SIGN_IDENTITY=$(security find-identity -v -p codesigning \
        | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)
    if [ -z "$SIGN_IDENTITY" ]; then
        echo "没有找到 Developer ID Application 证书，无法做正式发布" >&2
        exit 1
    fi
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

swiftc -O -swift-version 5 -target "arm64-apple-macos$MIN_MACOS" \
    Sources/*.swift -o "$APP/Contents/MacOS/FloatingLyrics"

mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>local.floatinglyrics</string>
    <key>CFBundleName</key><string>FloatingLyrics</string>
    <key>CFBundleExecutable</key><string>FloatingLyrics</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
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

# “音乐”打开时跟着打开：一个由系统在登录时拉起的后台守候进程，用户在设置里打开才会注册
mkdir -p "$APP/Contents/Library/LaunchAgents"
cat > "$APP/Contents/Library/LaunchAgents/local.floatinglyrics.watcher.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>local.floatinglyrics.watcher</string>
    <key>BundleProgram</key><string>Contents/MacOS/FloatingLyrics</string>
    <key>ProgramArguments</key>
    <array><string>FloatingLyrics</string><string>--watch</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>ProcessType</key><string>Background</string>
</dict>
</plist>
EOF

if [ "$SIGN_IDENTITY" = "-" ]; then
    codesign --force --sign - "$APP"
else
    codesign --force --options runtime --timestamp \
        --entitlements FloatingLyrics.entitlements --sign "$SIGN_IDENTITY" "$APP"
fi
echo "已生成 $APP（签名：$SIGN_IDENTITY）"

if [ "$MODE" = "--package" ] || [ "$MODE" = "--release" ]; then
    mkdir -p dist
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
fi

if [ "$MODE" = "--release" ]; then
    echo "正在提交苹果公证，通常需要几分钟…"
    xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    # 把公证结果钉在应用上，这样离线也能通过验证，然后重新压缩
    xcrun stapler staple "$APP"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
    spctl --assess --type execute --verbose "$APP"
fi

if [ -f "$ZIP" ] && [ -n "$MODE" ]; then
    # 校验值和安装包一起发布，下载的人可以用 shasum -a 256 -c 核对
    (cd dist && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")
    echo "已生成 $ZIP"
    cat "$ZIP.sha256"
fi

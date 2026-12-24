#!/bin/sh
# 编译发布版并打包成 build/TickerBar.app。加 --install 会装到 ~/Applications 并重新打开
set -e
cd "$(dirname "$0")/.."
swift build -c release --product TickerBar
APP=build/TickerBar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/TickerBar" "$APP/Contents/MacOS/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.rayden-lei.tickerbar</string>
<key>CFBundleName</key><string>TickerBar</string>
<key>CFBundleExecutable</key><string>TickerBar</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
# 只在本机用，临时签名就够；换签名会让系统重新询问通知权限
codesign --force --sign - "$APP"
echo "打包好了：$APP"
[ "$1" = "--install" ] || exit 0
mkdir -p "$HOME/Applications"
pkill -x TickerBar 2>/dev/null && sleep 1 || true
rm -rf "$HOME/Applications/TickerBar.app"
cp -R "$APP" "$HOME/Applications/"
open "$HOME/Applications/TickerBar.app"
echo "已安装并打开：$HOME/Applications/TickerBar.app"

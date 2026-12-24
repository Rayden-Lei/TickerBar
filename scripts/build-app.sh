#!/bin/sh
# 编译发布版并打包成 build/TickerBar.app。
#   --install  装到 ~/Applications 并重新打开
#   --zip      同时支持 Apple 芯片和 Intel，另外压成 build/TickerBar-版本号.zip，发布用
set -e
cd "$(dirname "$0")/.."
VERSION=1.0.0
APP=build/TickerBar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
BIN="$APP/Contents/MacOS/TickerBar"

# 编译一次，把程序拷到第一个参数的位置；其余参数交给 swift build
compile() {
  TARGET="$1"; shift
  swift build -c release --product TickerBar "$@"
  cp "$(swift build -c release --product TickerBar "$@" --show-bin-path)/TickerBar" "$TARGET"
}
if [ "$1" = "--zip" ]; then
  for ARCH in arm64 x86_64; do
    compile "build/TickerBar-$ARCH" --triple "$ARCH-apple-macosx26.0" --scratch-path ".build/$ARCH"
  done
  lipo -create build/TickerBar-arm64 build/TickerBar-x86_64 -output "$BIN"
else
  compile "$BIN"
fi

# 调试信息里有编译这台电脑的目录名，不能带出去
strip -S -x "$BIN"
if LC_ALL=C grep -a -q "$HOME" "$BIN"; then echo "程序里还带着本机路径 $HOME，不打包" >&2; exit 1; fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.rayden-lei.tickerbar</string>
<key>CFBundleName</key><string>TickerBar</string>
<key>CFBundleExecutable</key><string>TickerBar</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
# 没有开发者证书，用临时签名；换签名会让系统重新询问通知权限
codesign --force --sign - "$APP"
echo "打包好了：$APP"
if [ "$1" = "--zip" ]; then
  ZIP="build/TickerBar-$VERSION.zip"
  rm -f "$ZIP"
  TZ=UTC ditto -c -k --norsrc --noextattr --keepParent "$APP" "$ZIP"
  echo "压缩包：$ZIP"
  shasum -a 256 "$ZIP"
fi
[ "$1" = "--install" ] || exit 0
mkdir -p "$HOME/Applications"
pkill -x TickerBar 2>/dev/null && sleep 1 || true
rm -rf "$HOME/Applications/TickerBar.app"
cp -R "$APP" "$HOME/Applications/"
open "$HOME/Applications/TickerBar.app"
echo "已安装并打开：$HOME/Applications/TickerBar.app"

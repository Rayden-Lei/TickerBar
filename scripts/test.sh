#!/bin/sh
# 只装了命令行工具、没装 Xcode 时，swift test 找不到测试框架的宏插件，要手动指给它
cd "$(dirname "$0")/.." || exit 1
PLUGINS="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [ -d "$PLUGINS" ]; then exec swift test -Xswiftc -plugin-path -Xswiftc "$PLUGINS" "$@"; fi
exec swift test "$@"

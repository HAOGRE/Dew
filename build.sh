#!/bin/sh
# 编译并打包成 build/ThawLite.app（本地临时签名）。
set -eu
cd "$(dirname "$0")"

swift build -c release
bin="$(swift build -c release --show-bin-path)/ThawLite"

app=build/ThawLite.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/ThawLite"
cp Resources/Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"

echo "已生成 $app"

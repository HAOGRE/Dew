#!/bin/sh
# 编译并打包成 build/Dew.app（本地临时签名）。
set -eu
cd "$(dirname "$0")"

swift build -c release
bin="$(swift build -c release --show-bin-path)/Dew"

app=build/Dew.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/Dew"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp -R Resources/*.lproj "$app/Contents/Resources/"
codesign --force --sign - "$app"

echo "已生成 $app"

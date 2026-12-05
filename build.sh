#!/bin/sh
# 编译并打包成 build/Dew.app（本地临时签名）。UNIVERSAL=1 时同时编 Apple 芯片和 Intel（发布用）。
set -eu
cd "$(dirname "$0")"

if [ "${UNIVERSAL:-0}" = 1 ]; then
    set -- --arch arm64 --arch x86_64
else
    set --
fi
swift build -c release "$@"
bin="$(swift build -c release "$@" --show-bin-path)/Dew"

app=build/Dew.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/Dew"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp -R Resources/*.lproj "$app/Contents/Resources/"
codesign --force --sign - "$app"

echo "已生成 $app"

#!/bin/sh
# 编译并打包成 build/Dew.app（默认本地临时签名；可通过 CODESIGN_IDENTITY 指定开发者证书）。
# UNIVERSAL=1 时同时编 Apple 芯片和 Intel（发布用）。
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
if [ -f Resources/AppIcon.icns ]; then
    cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
fi
find "$app" -name '.DS_Store' -delete

identity="${CODESIGN_IDENTITY:-"-"}"
if [ "$identity" = "-" ]; then
    codesign --force --sign - "$app"
else
    codesign --force --options runtime --timestamp --sign "$identity" "$app"
fi
codesign --verify --deep --strict "$app"

echo "已生成 $app"

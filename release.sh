#!/bin/sh
# 生成发布用的 dist/Dew-<版本>.dmg：通用二进制（Apple 芯片 + Intel），打开后把 Dew 拖进「应用程序」。
set -eu
cd "$(dirname "$0")"

UNIVERSAL=1 ./build.sh
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
dmg="dist/Dew-$version.dmg"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

cp -R build/Dew.app "$stage/"
ln -s /Applications "$stage/Applications"
mkdir -p dist
rm -f "$dmg"
hdiutil create -volname "Dew $version" -srcfolder "$stage" -fs HFS+ -format UDZO -imagekey zlib-level=9 "$dmg" >/dev/null
shasum -a 256 "$dmg"
echo "已生成 $dmg"

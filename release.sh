#!/bin/sh
# 生成发布用的 dist/Dew-<版本>.dmg：通用二进制（Apple 芯片 + Intel），附带自定义卷标图标。
set -eu
cd "$(dirname "$0")"

UNIVERSAL=1 ./build.sh

archs="$(lipo -archs build/Dew.app/Contents/MacOS/Dew)"
case "$archs" in
    *arm64*x86_64*|*x86_64*arm64*) ;;
    *) echo "错误：非通用二进制 ($archs)" >&2; exit 1 ;;
esac

version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
dmg="dist/Dew-$version.dmg"
stage=$(mktemp -d)
rw_dmg="$stage/rw.dmg"
mount_dir="$stage/mount"
mkdir -p "$stage/root" "$mount_dir" dist
trap 'hdiutil detach "$mount_dir" -force -quiet 2>/dev/null || true; rm -rf "$stage"' EXIT INT TERM

ditto build/Dew.app "$stage/root/Dew.app"
ln -s /Applications "$stage/root/Applications"

hdiutil create -volname "Dew $version" -srcfolder "$stage/root" -fs HFS+ -format UDRW "$rw_dmg" >/dev/null
hdiutil attach "$rw_dmg" -mountpoint "$mount_dir" -nobrowse -noverify -noautoopen >/dev/null

if [ -f Resources/AppIcon.icns ] && [ -x /usr/bin/SetFile ]; then
    cp Resources/AppIcon.icns "$mount_dir/.VolumeIcon.icns"
    /usr/bin/SetFile -a V "$mount_dir/.VolumeIcon.icns"
    /usr/bin/SetFile -a C "$mount_dir"
fi
rm -rf "$mount_dir/.fseventsd" "$mount_dir/.Trashes" 2>/dev/null || true
sync
hdiutil detach "$mount_dir" >/dev/null 2>&1 || { sleep 1; hdiutil detach "$mount_dir" -force >/dev/null; }

rm -f "$dmg"
hdiutil convert "$rw_dmg" -format UDZO -imagekey zlib-level=9 -o "$dmg" >/dev/null

identity="${CODESIGN_IDENTITY:-"-"}"
if [ "$identity" != "-" ]; then
    codesign --force --timestamp --sign "$identity" "$dmg"
    codesign --verify "$dmg"
fi

shasum -a 256 "$dmg"
echo "已生成 $dmg"

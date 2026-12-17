#!/bin/sh
# 编译并打包为 dist/UU-vdisplay-<版本>.dmg（内含 app 与“应用程序”快捷方式）。
# 在临时目录组装：项目放在 iCloud 时，系统会给 build/ 里的 app 加扩展属性，导致签名校验失败。
set -e
cd "$(dirname "$0")"
./build.sh
VERSION="$(cat VERSION)"
NAME="UU 虚拟屏"
DMG="dist/UU-vdisplay-$VERSION.dmg"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

ditto --norsrc --noextattr "build/$NAME.app" "$STAGE/$NAME.app"
xattr -cr "$STAGE/$NAME.app"
codesign --force --sign - "$STAGE/$NAME.app"
codesign --verify --deep --strict "$STAGE/$NAME.app"
ln -s /Applications "$STAGE/Applications"

mkdir -p dist
rm -f "$DMG"
hdiutil create -volname "$NAME $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null 2>&1
shasum -a 256 "$DMG"

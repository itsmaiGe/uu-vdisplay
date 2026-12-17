#!/bin/sh
# 编译并打包为 dist/UU-vdisplay-<版本>.dmg（内含 app 与“应用程序”快捷方式）。
# 在临时目录组装：项目放在 iCloud 时，系统会给 build/ 里的 app 加扩展属性，导致签名校验失败。
set -e
cd "$(dirname "$0")"
./build.sh
VERSION="$(cat VERSION)"
NAME="UU 虚拟屏"
DMG="dist/UU-vdisplay-$VERSION.dmg"
WORK="$(mktemp -d)"
STAGE="$WORK/stage"
trap 'rm -rf "$WORK"' EXIT
mkdir "$STAGE"

ditto --norsrc --noextattr "build/$NAME.app" "$STAGE/$NAME.app"
xattr -cr "$STAGE/$NAME.app"
codesign --force --sign - "$STAGE/$NAME.app"
codesign --verify --deep --strict "$STAGE/$NAME.app"
ln -s /Applications "$STAGE/Applications"

# 先在临时目录生成，成功后再替换 dist 里的旧文件
hdiutil create -quiet -volname "$NAME $VERSION" -srcfolder "$STAGE" -format UDZO "$WORK/out.dmg"
mkdir -p dist
mv -f "$WORK/out.dmg" "$DMG"
shasum -a 256 "$DMG"

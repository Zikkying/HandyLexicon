#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)
name="HandyLexicon-$version-universal"
image="dist/$name.dmg"
[[ ! -e "$image" ]] || { echo "Already exists: $image" >&2; exit 1; }
./script/build.sh --universal
stage=$(mktemp -d "${TMPDIR:-/tmp}/HandyLexiconDMG.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/HandyLexicon.app"
/usr/bin/ditto --norsrc --noextattr dist/HandyLexicon.app "$app"
/usr/bin/lipo "$app/Contents/MacOS/HandyLexicon" -verify_arch arm64 x86_64
/usr/bin/codesign --verify --strict --all-architectures "$app"
ln -s /Applications "$stage/Applications"
cat > "$stage/安装说明.txt" <<'GUIDE'
HandyLexicon · Handy 词库助手

需要 macOS 14 或更高版本，请先安装 Handy 并确认能正常听写。
https://github.com/cjpais/Handy

1. 把 HandyLexicon.app 拖到旁边的 Applications 文件夹。
2. 弹出磁盘映像，从「应用程序」打开 HandyLexicon。
3. 选择允许学习改词的应用。首次体验可以选择「仅文本编辑」。
4. 在系统设置中允许 HandyLexicon 使用辅助功能。
5. 在允许的应用中听写并修改一个词。点击菜单栏「词」查看候选词。

这是临时签名版本，未经 Apple 公证。如果 macOS 阻止打开，请先确认文件来源和校验值。
只有确认信任时，再按 Apple 指引单独批准打开。
https://support.apple.com/zh-cn/102445

Drag HandyLexicon.app to Applications. Eject this disk and open the installed app.
Choose which apps to allow, then grant Accessibility permission to learn corrections.
Requires Handy and macOS 14 or later. This build is ad hoc signed and not notarized.

https://github.com/Zikkying/HandyLexicon
GUIDE
/usr/bin/hdiutil create -volname "HandyLexicon $version" -fs HFS+ -format UDZO \
    -srcfolder "$stage" "$image"
/usr/bin/hdiutil verify "$image"
(cd dist && /usr/bin/shasum -a 256 "$name.dmg" > "$name.dmg.sha256")

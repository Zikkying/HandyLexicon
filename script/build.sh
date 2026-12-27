#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist
stage=$(mktemp -d "${TMPDIR:-/tmp}/HandyLexicon.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/HandyLexicon.app"
out="$app/Contents"
mkdir -p "$out/MacOS" "$out/Resources"
archs=("$(uname -m)")
if [[ "${1:-}" == --universal ]]; then archs=(arm64 x86_64); fi
slices=()
for arch in "${archs[@]}"; do
    mkdir -p ".build/$arch"
    /usr/bin/swiftc -O -whole-module-optimization -target "$arch-apple-macosx14.0" \
        -module-cache-path ".build/$arch" -file-prefix-map "$PWD=." \
        main.swift Observer.swift Words.swift Learning.swift Setup.swift -o "$stage/$arch"
    slices+=("$stage/$arch")
done
/usr/bin/lipo -create "${slices[@]}" -output "$out/MacOS/HandyLexicon"
/bin/cp Info.plist "$out/"
/bin/cp LICENSE transcription "$out/Resources/"
/usr/bin/sips -s format icns assets/HandyLexicon.png --out "$out/Resources/HandyLexicon.icns" >/dev/null
/usr/bin/xattr -cr "$app"
/usr/bin/codesign --force --sign - --options runtime "$app"
/usr/bin/codesign --verify --all-architectures --strict "$app"
target="dist/HandyLexicon.app"
if [[ -e "$target" || -L "$target" ]]; then
    [[ ! -L "$target" && "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist")" == org.handylexicon.HandyLexicon ]] || exit 1
    mv "$target" "$stage/previous.app"
fi
/usr/bin/ditto --norsrc --noextattr "$app" "$target"
echo "Built $target"

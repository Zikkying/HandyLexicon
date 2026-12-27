#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=14.0
mkdir -p .build/cache dist
stage=$(mktemp -d "${TMPDIR:-/tmp}/HandyLexicon.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/HandyLexicon.app"
out="$app/Contents"
mkdir -p "$out/MacOS" "$out/Resources"
/usr/bin/swiftc -module-cache-path .build/cache main.swift Observer.swift Words.swift \
    -o "$out/MacOS/HandyLexicon"
/bin/cp Info.plist "$out/"
/bin/cp lexicon.py "$out/Resources/"
/usr/bin/sips -s format icns assets/HandyLexicon.png --out "$out/Resources/HandyLexicon.icns" >/dev/null
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"
# Only replace a previous build of this bundle.
target="dist/HandyLexicon.app"
if [[ -e "$target" || -L "$target" ]]; then
    [[ ! -L "$target" && "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist")" == org.handylexicon.HandyLexicon ]] || exit 1
    mv "$target" "$stage/previous.app"
fi
/usr/bin/ditto --norsrc --noextattr "$app" "$target"
echo "Built $target"

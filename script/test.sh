#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
/usr/bin/python3 -B -m unittest -v test_lexicon
cache=".build/$(uname -m)"
mkdir -p "$cache"
for suite in TestWords TestFocus; do
    /usr/bin/swiftc -target "$(uname -m)-apple-macosx14.0" -module-cache-path "$cache" Words.swift Observer.swift "$suite.swift" -o ".build/$suite"
    ".build/$suite"
done

# Exercise the installed hook against a disposable home directory.
sandbox=$(mktemp -d "${TMPDIR:-/tmp}/LexiconTest.XXXXXXXX")
trap 'rm -rf "$sandbox"' EXIT
export HOME="$sandbox/test home"
export CFFIXED_USER_HOME="$HOME"
mkdir -p "$HOME"
./script/install.sh com.example.LexiconTest
app="$HOME/Applications/HandyLexicon.app/Contents/MacOS/HandyLexicon"
hook="$HOME/Library/Application Support/com.pais.handy/hooks/transcription"
/usr/bin/python3 -B test_native.py "$app" -v
for input in '["用 swiftui","用 SwiftUI"]' '["介绍 swiftui","介绍 SwiftUI"]'; do
    printf '%s' "$input" | "$app" --observe
done
"$app" --sync
[[ $(printf 'swiftui' | "$app" --preview) == SwiftUI ]]
[[ $(printf 'swiftui' | "$hook") == swiftui ]]
[[ $(printf '["晴花瓷","青花瓷"]' | "$app" --same-sound) == yes ]]
if ./script/install.sh com.apple.TextEdit 2>/dev/null; then exit 1; fi
mv "$HOME/Applications/HandyLexicon.app" "$sandbox/disabled.app"
printf '# existing hook\n' > "$hook"
if ./script/install.sh com.apple.TextEdit 2>/dev/null; then exit 1; fi
[[ $(cat "$hook") == '# existing hook' ]]
[[ $(printf 'unchanged' | ./transcription) == unchanged ]]
echo 'PASS: isolated install, learning, preview, allowlist, hook fallback and existing files'

#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
dest="$HOME/Applications/HandyLexicon.app"
data="$HOME/Library/Application Support/org.handylexicon.HandyLexicon"
hook="$HOME/Library/Application Support/com.pais.handy/hooks/transcription"
if [[ $# -lt 1 ]]; then
    echo 'Supply one or more app bundle IDs, e.g. ./script/install.sh com.apple.TextEdit' >&2
    exit 2
fi
for app in "$@"; do
    [[ "$app" =~ ^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+$ ]] || { echo 'Invalid bundle ID' >&2; exit 2; }
done
for file in "$dest" "$hook" "$data/allowed-apps.txt"; do
    if [[ -e "$file" || -L "$file" ]]; then
        echo "Already exists, leaving it unchanged: $file" >&2
        exit 1
    fi
done
/usr/bin/python3 -I -B -c 'import sys; assert sys.version_info >= (3, 9)'
./script/build.sh
mkdir -p "$(dirname "$dest")" "$(dirname "$hook")" "$data"
/usr/bin/ditto --norsrc --noextattr dist/HandyLexicon.app "$dest"
/usr/bin/codesign --verify --strict "$dest"
set -C
printf '%s\n' "$@" > "$data/allowed-apps.txt"
cat transcription > "$hook"
chmod 700 "$hook"
echo 'Installed. Start the app with: open "$HOME/Applications/HandyLexicon.app"'

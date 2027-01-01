#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "Finish installing Apple's Command Line Tools, then run this again."
    xcode-select --install || true
    exit 1
fi
app="$HOME/Applications/Ticky.app"
tmp=$(mktemp -d)
bundle="$tmp/Ticky.app/Contents"
mkdir -p "$bundle/MacOS" "$HOME/Applications"
cp Info.plist "$bundle/"
mkdir -p "$bundle/Resources"
cp Ticky.icns "$bundle/Resources/"
xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library -Osize -target arm64-apple-macosx14.0 Ticky.swift -o "$bundle/MacOS/Ticky"
codesign --force --sign - "$tmp/Ticky.app"
codesign --verify "$tmp/Ticky.app"
if pgrep -x Ticky >/dev/null; then
    echo "Quit Ticky using its power button, then rerun this installer."
    exit 1
fi
backup=$(mktemp -d "$HOME/Applications/Ticky-backup.XXXXXXXX")
echo "Backup folder $backup"
data="$HOME/Library/Application Support/Ticky/items.json"
if [[ -f "$data" ]]; then cp -p "$data" "$backup/items.json"; fi
if [[ -e "$app" ]]; then
    [[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Contents/Info.plist")" == local.ticky.menubar ]] || exit 1
    mv "$app" "$backup/Ticky.app"
fi
if ! mv "$tmp/Ticky.app" "$app"; then
    if [[ -e "$backup/Ticky.app" && ! -e "$app" ]]; then mv "$backup/Ticky.app" "$app"; fi
    exit 1
fi
open "$app"
echo "Installed Ticky 3.4. Look for v3.4 beside the tab buttons."

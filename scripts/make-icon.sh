#!/bin/zsh
# Resources/AppIcon.icns を作り直す（scripts/make-icon.swift → iconset → icns）。普段は実行しなくてよい（icns はコミット済み）。
set -euo pipefail
ROOT="${0:A:h:h}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
swift "$ROOT/scripts/make-icon.swift" "$TMP/icon-1024.png"
SET="$TMP/AppIcon.iconset"; mkdir -p "$SET"
for s in 16 32 128 256 512; do
    sips -z $s $s "$TMP/icon-1024.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$TMP/icon-1024.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
mkdir -p "$ROOT/Resources"
iconutil -c icns "$SET" -o "$ROOT/Resources/AppIcon.icns"
cp "$TMP/icon-1024.png" "$ROOT/Resources/AppIcon-preview.png"
echo "done: Resources/AppIcon.icns"

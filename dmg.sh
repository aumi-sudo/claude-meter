#!/bin/zsh
# Packs the built app into a DMG:  ./dmg.sh "/path/to/Claude Meter.dmg"
set -e
cd "${0:A:h}"
OUT="${1:-build/Claude Meter.dmg}"
[[ -e "$OUT" ]] && { echo "Already exists: $OUT"; exit 1; }
S=$(mktemp -d); trap 'rm -rf "$S"' EXIT
ditto "build/Claude Meter.app" "$S/Claude Meter.app"
ln -s /Applications "$S/Applications"
hdiutil create -quiet -volname "Claude Meter" -srcfolder "$S" -fs HFS+ -format UDZO "$OUT"
echo "Created $OUT"

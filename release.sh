#!/bin/zsh
# Publishes an update to everyone:  ./release.sh 1.3 notes.md
# DRY=1 only makes the files in ./build/release, for checking.
# Signing needs the private key in ~/.config/claude-meter/update-key. Back it up: without it, installed copies can't be updated.
set -e
cd "${0:A:h}"
V="$1"; NOTES="${2:A}"; KEY="$HOME/.config/claude-meter/update-key"; OUT=build/release
[[ "$V" == <->.<->(|.<->) && -f "$NOTES" ]] || { echo "Usage: ./release.sh 1.3 notes.md"; exit 1; }
if [[ -z "$DRY" ]]; then
  [[ "$(git branch --show-current)" == main && -z "$(git status --porcelain)" ]] || { echo "Commit everything on main first."; exit 1; }
  [[ -z "$(git tag -l "v$V")" ]] || { echo "v$V already exists."; exit 1; }
fi
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
swiftc Tools/sign.swift -o "$T/sign"
grep -qF "\"$("$T/sign" public "$KEY")\"" Sources/Updater.swift || { echo "This key doesn't match the one in the app."; exit 1; }
[[ "$(<VERSION)" == "$V" ]] || echo "$V" > VERSION
./test.sh
./build.sh
rm -rf "$OUT"; mkdir -p "$OUT"
./dmg.sh "$OUT/Claude-Meter-$V.dmg"
ditto -c -k --keepParent "build/Claude Meter.app" "$OUT/Claude-Meter.zip"
"$T/sign" file "$KEY" "$OUT/Claude-Meter.zip"
[[ -n "$DRY" ]] && { echo "Ready in $OUT"; exit 0; }
[[ -z "$(git status --porcelain)" ]] || git commit -qam "Release $V"
git tag "v$V"
git -c credential.helper= -c credential.helper='!gh auth git-credential' push -q --atomic origin main "v$V"
gh release create "v$V" "$OUT"/* --repo aumi-sudo/claude-meter --verify-tag --latest --title "Claude Meter $V" --notes-file "$NOTES"

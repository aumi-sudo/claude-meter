#!/bin/zsh
# Builds "Claude Meter.app" into ./build
# Another icon: ICON=warning-c ./build.sh   (any name in ./icons, without .svg)
# TEST=1 builds a separate copy into ./build/test, with the checks from ./Tests included.
set -e
cd "${0:A:h}"
VERSION=$(<VERSION); OUT=build; ID=local.claude-meter; FLAGS=(-O -swift-version 5 -target arm64-apple-macosx14.0); TESTS=()
[[ -n "$TEST" ]] && { OUT=build/test; ID+=.test; FLAGS+=(-D TESTING); TESTS=(Tests/*.swift) }
APP="$OUT/Claude Meter.app"; W="$APP/Contents/Library/Claude Meter Watcher.app"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$APP/Contents/"{MacOS,Resources} "$W/Contents/"{MacOS,Resources}
plist() { cat > "$1/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$2</string>
<key>CFBundleName</key><string>$3</string>
<key>CFBundleExecutable</key><string>$4</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>$5</key><true/>
</dict></plist>
P
}
plist "$APP" $ID "Claude Meter" ClaudeMeter LSUIElement
plist "$W" $ID.watcher "Claude Meter Watcher" Watcher LSBackgroundOnly
swiftc $FLAGS Sources/*.swift Shared/*.swift $TESTS -o "$APP/Contents/MacOS/ClaudeMeter" & A=$!
swiftc $FLAGS Watcher/*.swift Shared/*.swift -o "$W/Contents/MacOS/Watcher" & B=$!
swiftc icons/render.swift -o "$T/render"
"$T/render" "icons/${ICON:-ray-gauge}.svg" "$T/AppIcon.iconset"
iconutil -c icns "$T/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
cp "$APP/Contents/Resources/AppIcon.icns" "$W/Contents/Resources/"
wait $A; wait $B
for a in "$W" "$APP"; do
  strip -x "$a"/Contents/MacOS/* 2>/dev/null
  # The hardened runtime stops other programs from loading their code into the app.
  codesign --force --options runtime -s - "$a"
done
echo "Built $APP"

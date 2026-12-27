#!/bin/zsh
# Builds "Claude Meter.app" into ./build
# Another icon: ICON=warning-c ./build.sh   (any name in ./icons, without .svg)
set -e
cd "${0:A:h}"
APP="build/Claude Meter.app"; W="$APP/Contents/Library/Claude Meter Watcher.app"
mkdir -p "$APP/Contents/Resources" "$W/Contents/Resources" "$APP/Contents/MacOS" "$W/Contents/MacOS"
plist() { cat > "$1" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$2</string>
<key>CFBundleName</key><string>$3</string>
<key>CFBundleExecutable</key><string>$4</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>$5</key><true/>
</dict></plist>
P
}
plist "$APP/Contents/Info.plist" local.claude-meter "Claude Meter" ClaudeMeter LSUIElement
plist "$W/Contents/Info.plist" local.claude-meter.watcher "Claude Meter Watcher" Watcher LSBackgroundOnly
swiftc -O -swift-version 5 -target arm64-apple-macosx14.0 Sources/*.swift -o "$APP/Contents/MacOS/ClaudeMeter" &
A=$!
swiftc -O -swift-version 5 -target arm64-apple-macosx14.0 Watcher/main.swift -o "$W/Contents/MacOS/Watcher" &
B=$!
T=$(mktemp -d)
swiftc icons/render.swift -o "$T/render" && "$T/render" "icons/${ICON:-ray-gauge}.svg" "$T/AppIcon.iconset"
iconutil -c icns "$T/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
cp "$APP/Contents/Resources/AppIcon.icns" "$W/Contents/Resources/AppIcon.icns"
wait $A; wait $B
codesign --force -s - "$W"
codesign --force -s - "$APP"
echo "Built $APP"

#!/bin/zsh
# Builds and installs to ~/Applications. The app sets up its own background helper.
set -e
cd "${0:A:h}"
./build.sh
D="$HOME/Applications/Claude Meter.app"
launchctl bootout "gui/$UID/local.claude-meter.watcher" 2>/dev/null || true
pkill -f "Claude Meter.app/Contents/MacOS/ClaudeMeter$" 2>/dev/null || true
mkdir -p "$HOME/Applications"
ditto "build/Claude Meter.app" "$D"
touch "$D"
sleep 1
open -g "$D"
echo "Installed $D"

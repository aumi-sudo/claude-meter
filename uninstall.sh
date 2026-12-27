#!/bin/zsh
# Stops and removes the widget and its watcher. Your Claude Code login is left alone.
L=local.claude-meter.watcher
launchctl bootout "gui/$UID/$L" 2>/dev/null
pkill -f "Claude Meter.app/Contents/MacOS/ClaudeMeter$"
rm -f "$HOME/Library/LaunchAgents/$L.plist"
rm -rf "$HOME/Applications/Claude Meter.app" "/Applications/Claude Meter.app" "$HOME/Library/Application Support/Claude Meter"
defaults delete local.claude-meter 2>/dev/null
echo "Removed"

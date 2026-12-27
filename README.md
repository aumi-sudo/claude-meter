# Claude Meter

A small, unofficial macOS menu bar widget that shows how much of Claude's 5-hour limit you've used. Click it for the session and weekly details.

- Donut and percentage in the menu bar, with warnings at 50%, 80% and 90%
- Notifications at those levels and when the 5-hour limit resets
- Five themes: Standard, Phosphor, Text Dashboard, Classic Mac, Handheld LCD
- Opens and quits with the Claude app

## Requirements

An Apple silicon Mac with macOS 14 or later, the Claude app (with its Code tab opened at least once), and Apple's command-line tools to build.

## Scripts

| Command | What it does |
|---|---|
| `./install.sh` | Builds and installs to `~/Applications` |
| `./build.sh` | Builds into `./build` only |
| `ICON=warning-c ./install.sh` | Installs with another icon from `./icons` |
| `./dmg.sh "Claude Meter.dmg"` | Packs the built app into a DMG |
| `./uninstall.sh` | Removes the app and its background helper |

Self-check after a build: `"build/Claude Meter.app/Contents/MacOS/ClaudeMeter" --selftest`

## How it works

It asks the Claude Code program for the usage figures. Claude Code owns the login, which happens in your browser; this app never sees it. The request it uses (`get_usage`) isn't officially documented, so a Claude update could break it.

A small helper (`Watcher`) starts at login and opens the widget when the Claude app opens.

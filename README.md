<img src="icons/ray-gauge.svg" width="120" alt="Claude Meter icon: a C-shaped gauge made of clay-colored rays, with a needle">

# Claude Meter

A small, unofficial macOS menu bar widget that shows how much of Claude's 5-hour limit you've used. Click it for the session and weekly details.

- Donut and percentage in the menu bar, with warnings at 50%, 80% and 90%
- Notifications at those levels and when the 5-hour limit resets
- Five themes: Standard, Phosphor, Text Dashboard, Classic Mac, Handheld LCD
- Opens and quits with the Claude app
- Tells you about new versions, or installs them by itself if you turn that on

## Screenshots

Shown with sample numbers. The donuts along the top of each picture are the menu bar item at different usage levels.

**Themes:** Standard, Phosphor, Text Dashboard, Classic Mac and Handheld LCD

![The five themes side by side at 35% session usage](screenshots/themes.png)

**Warning levels:** yellow from 50%, orange from 80% and red from 90%. Classic Mac uses denser stripes instead.

![The five themes at 92% session and 82% weekly usage](screenshots/warnings.png)

**Light mode:** Standard follows the system; the other themes stay dark.

<img src="screenshots/light.png" width="260" alt="The Standard theme in light mode at 55% session usage">

## Install

Download the DMG from the [latest release](https://github.com/aumi-sudo/claude-meter/releases/latest), drag Claude Meter to Applications, then open it once. The app isn't signed with a paid Apple developer account, so macOS may block the first launch. If it does, go to System Settings → Privacy & Security and choose Open Anyway.

## Updates

From version 1.2, Claude Meter checks GitHub when it opens and once a day after that. A notification and a note in the panel let you update now or skip that version. To always update without being asked, turn on "Update automatically" in the gear menu. Versions before 1.2 can't update themselves, so install 1.2 by hand once.

Updates must be signed with the developer's key, or the app refuses them.

## Requirements

An Apple silicon Mac with macOS 14 or later, the Claude app (with its Code tab opened at least once), and Apple's command-line tools to build.

## Scripts

| Command | What it does |
|---|---|
| `./install.sh` | Builds and installs to `~/Applications` |
| `./build.sh` | Builds into `./build` only |
| `ICON=warning-c ./install.sh` | Installs with another icon from `./icons` |
| `./dmg.sh "Claude Meter.dmg"` | Packs the built app into a DMG |
| `./test.sh` | Builds a separate test copy and runs the checks in `./Tests` |
| `./release.sh 1.3 notes.md` | Tests, signs and publishes an update (needs the signing key) |
| `./uninstall.sh` | Removes the app, its background helper and its settings |

## How it works

It asks the Claude Code program for the usage figures. Claude Code owns the login, which happens in your browser; this app never sees it. The request it uses (`get_usage`) isn't officially documented, so a Claude update could break it. It refreshes every 2 minutes, or every 5 once the figures stop changing.

A small helper (`Watcher`) starts at login and opens the widget when the Claude app opens.

## License

[MIT](LICENSE). Claude is a trademark of Anthropic, which has no part in this project.

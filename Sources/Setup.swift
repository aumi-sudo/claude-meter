import AppKit

/// Lets a drag-and-drop install work: the app installs its own background helper.
enum Setup {
    static let label = "local.claude-meter.watcher"
    static let plist = NSHomeDirectory() + "/Library/LaunchAgents/\(label).plist"

    static func inApplications(_ path: String) -> Bool {
        ["/Applications/", NSHomeDirectory() + "/Applications/"].contains { path.hasPrefix($0) }
    }
    static func agent(for app: String) -> NSDictionary {
        ["Label": label, "ProgramArguments": [app + "/Contents/Library/Claude Meter Watcher.app/Contents/MacOS/Watcher"],
         "RunAtLoad": true, "KeepAlive": ["SuccessfulExit": false], "LimitLoadToSessionType": "Aqua"]
    }
    @discardableResult private static func launchctl(_ args: String...) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    /// Makes the helper follow this copy of the app. Returns true if it had to change anything.
    static func ensureHelper() -> Bool {
        let want = agent(for: Bundle.main.bundlePath), gui = "gui/\(getuid())"
        if NSDictionary(contentsOfFile: plist) == want, launchctl("print", "\(gui)/\(label)") { return false }
        launchctl("bootout", "\(gui)/\(label)")
        try? FileManager.default.createDirectory(atPath: (plist as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        want.write(toFile: plist, atomically: true)
        for _ in 0..<5 where !launchctl("bootstrap", gui, plist) { usleep(400_000) }
        return true
    }

    static func say(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }

    /// Returns false when the app should quit instead of showing the widget.
    static func run(claudeIsOpen: Bool) -> Bool {
        if env["CLAUDE_METER_HOST"] != nil { return claudeIsOpen }
        guard inApplications(Bundle.main.bundlePath) else {
            say("Move Claude Meter to Applications", "Drag Claude Meter into your Applications folder, then open it from there.")
            return false
        }
        for a in NSRunningApplication.runningApplications(withBundleIdentifier: "local.claude-meter") where a.processIdentifier != getpid() { a.terminate() }
        if ensureHelper(), !claudeIsOpen {
            say("Claude Meter is ready", "It will appear in your menu bar whenever the Claude app is open.")
        }
        return claudeIsOpen
    }
}

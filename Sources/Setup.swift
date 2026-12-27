import AppKit

/// Lets a drag-and-drop install work: the app installs its own background helper.
enum Setup {
    private static let label = "local.claude-meter.watcher"

    static func inApplications(_ path: String) -> Bool {
        ["/Applications/", NSHomeDirectory() + "/Applications/"].contains(where: path.hasPrefix)
    }

    /// Runs `action` until it works, up to five times.
    static func retry(pause: UInt32 = 400_000, _ action: () -> Bool) -> Bool {
        for _ in 0..<5 {
            if action() { return true }
            usleep(pause)
        }
        return false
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

    /// Makes the helper follow this copy of the app. Returns true if it was newly set up.
    private static func ensureHelper() -> Bool {
        let agents = URL.libraryDirectory.appending(path: "LaunchAgents"), plist = agents.appending(path: "\(label).plist")
        let want: NSDictionary = [
            "Label": label, "RunAtLoad": true, "KeepAlive": ["SuccessfulExit": false], "LimitLoadToSessionType": "Aqua",
            "ProgramArguments": [Bundle.main.bundlePath + "/Contents/Library/Claude Meter Watcher.app/Contents/MacOS/Watcher"]]
        let gui = "gui/\(getuid())"
        if NSDictionary(contentsOf: plist) == want, launchctl("print", "\(gui)/\(label)") { return false }
        launchctl("bootout", "\(gui)/\(label)")
        try? FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
        guard (try? want.write(to: plist)) != nil else { return false }
        return retry { launchctl("bootstrap", gui, plist.path) }
    }

    private static func say(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }

    /// Returns false when the app should quit instead of showing the widget.
    static func run() -> Bool {
        let claudeIsOpen = isRunning(claudeID)
        #if !TESTING
        guard inApplications(Bundle.main.bundlePath) else {
            say("Move Claude Meter to Applications", "Drag Claude Meter into your Applications folder, then open it from there.")
            return false
        }
        for a in NSRunningApplication.runningApplications(withBundleIdentifier: "local.claude-meter") where a != .current { a.terminate() }
        if ensureHelper(), !claudeIsOpen {
            say("Claude Meter is ready", "It will appear in your menu bar whenever the Claude app is open.")
        }
        #endif
        return claudeIsOpen
    }
}

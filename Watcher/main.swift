import AppKit

// Opens Claude Meter whenever the Claude app opens. The widget quits itself.
let claudeID = ProcessInfo.processInfo.environment["CLAUDE_METER_HOST"] ?? "com.anthropic.claudefordesktop"
let widget = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

func running(_ id: String) -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty }

/// Opens the widget, then checks it is really there and tries again if not.
func openWidget(tries: Int = 5) {
    guard tries > 0, running(claudeID), !running("local.claude-meter") else { return }
    let c = NSWorkspace.OpenConfiguration()
    c.activates = false
    if let h = ProcessInfo.processInfo.environment["CLAUDE_METER_HOST"] { c.environment = ["CLAUDE_METER_HOST": h] }
    NSWorkspace.shared.openApplication(at: widget, configuration: c)
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { openWidget(tries: tries - 1) }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { n in
    let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    // A short wait lets an old widget finish quitting when Claude restarts.
    if a?.bundleIdentifier == claudeID { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { openWidget() }; DispatchQueue.main.asyncAfter(deadline: .now() + 6) { openWidget() } }
}
// Checked twice: something else may hold the widget's place for a moment.
openWidget()
DispatchQueue.main.asyncAfter(deadline: .now() + 4) { openWidget() }
app.run()

import AppKit

// Opens Claude Meter whenever the Claude app opens. The widget quits itself.
let widget = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let widgetID = Bundle(url: widget)?.bundleIdentifier ?? "local.claude-meter"

/// Checks a few times, because macOS can ignore a request while an old copy is still quitting.
func openWidget(after delay: Double) {
    for wait in [0.0, 3, 6] {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + wait) {
            guard isRunning(claudeID), !isRunning(widgetID) else { return }
            let c = NSWorkspace.OpenConfiguration()
            c.activates = false
            #if TESTING
            c.environment = ["CLAUDE_METER_HOST": claudeID]
            #endif
            NSWorkspace.shared.openApplication(at: widget, configuration: c)
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
onClaude(NSWorkspace.didLaunchApplicationNotification) { openWidget(after: 2) }
openWidget(after: 0)
app.run()

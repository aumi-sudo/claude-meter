import AppKit

// Compiled into both the widget and its helper.
#if TESTING
/// A test build can follow a stand-in app, so the real Claude app needn't be quit.
let claudeID = ProcessInfo.processInfo.environment["CLAUDE_METER_HOST"] ?? "com.anthropic.claudefordesktop"
#else
let claudeID = "com.anthropic.claudefordesktop"
#endif

func isRunning(_ id: String) -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty }

/// Calls back when the Claude app opens or quits.
func onClaude(_ event: NSNotification.Name, _ action: @escaping () -> Void) {
    NSWorkspace.shared.notificationCenter.addObserver(forName: event, object: nil, queue: .main) { n in
        let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if app?.bundleIdentifier == claudeID { action() }
    }
}

import AppKit
import SwiftUI
import UserNotifications

let claudeID = ProcessInfo.processInfo.environment["CLAUDE_METER_HOST"] ?? "com.anthropic.claudefordesktop"
let env = ProcessInfo.processInfo.environment

func donut(_ percent: Double, color: NSColor?) -> NSImage {
    let img = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
        let c = NSPoint(x: 8, y: 8), ink = color ?? .black
        func arc(_ f: Double, _ ink: NSColor) {
            let p = NSBezierPath()
            p.appendArc(withCenter: c, radius: 5.75, startAngle: 90, endAngle: 90 - 360 * f, clockwise: true)
            p.lineWidth = 3
            ink.setStroke()
            p.stroke()
        }
        arc(0.9999, ink.withAlphaComponent(0.28))
        if percent > 0 { arc(min(0.9999, max(0.03, percent / 100)), ink) }
        return true
    }
    img.isTemplate = color == nil
    return img
}

final class App: NSObject, NSApplicationDelegate, NSPopoverDelegate, UNUserNotificationCenterDelegate {
    let model = Model(), claude = ClaudeCode(), popover = NSPopover()
    var item: NSStatusItem!
    var resetTimer: Timer?
    var busy = false

    func applicationDidFinishLaunching(_ n: Notification) {
        let open = !NSRunningApplication.runningApplications(withBundleIdentifier: claudeID).isEmpty
        guard Setup.run(claudeIsOpen: open) else { return NSApp.terminate(nil) }
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == claudeID { NSApp.terminate(nil) }
        }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.refresh() }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageLeading
        model.refresh = { [weak self] in self?.refresh() }
        model.signIn = { [weak self] in self?.signIn() }
        model.cancel = { [weak self] in self?.claude.cancelSignIn() }
        model.submit = { [weak self] in self?.claude.submit(code: $0) }
        model.testAlert = { [weak self] in self?.notify("Test notification", "Usage alerts will look like this.") }
        model.quit = { NSApp.terminate(nil) }
        popover.behavior = .transient
        let dress: (Theme) -> Void = { [weak self] in self?.popover.appearance = $0 == .standard ? nil : NSAppearance(named: .darkAqua) }
        model.themeChanged = dress
        dress(model.theme)
        let host = NSHostingController(rootView: PanelView(model: model))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host

        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        draw()
        refresh()
        let t = Timer(timeInterval: 120, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = 15
        RunLoop.main.add(t, forMode: .common)
    }

    func applicationWillTerminate(_ n: Notification) { claude.cancelSignIn() }

    @objc func toggle() {
        guard let b = item.button else { return }
        if popover.isShown { return popover.performClose(nil) }
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        refresh()
    }

    func draw() {
        guard let b = item.button else { return }
        let ready = model.phase == .ready
        let p = model.reading?.session.percent ?? 0
        let color = ready ? warningColor(p) : nil
        b.image = donut(ready ? p : 0, color: color)
        let text = ready ? " \(Int(p.rounded()))%" : " –"
        b.attributedTitle = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: (ready ? warningTextColor(p) : nil) ?? .controlTextColor])
        b.appearsDisabled = model.error != nil
        b.setAccessibilityLabel(ready ? "Claude session usage \(Int(p.rounded())) percent" : "Claude usage")
    }

    func refresh() {
        guard !busy, model.phase != .signingIn else { return }
        busy = true
        model.refreshing = true
        DispatchQueue.global(qos: .utility).async {
            let result = Result { try ClaudeCode.fetch() }
            DispatchQueue.main.async { self.finish(result) }
        }
    }

    func finish(_ result: Result<Reading, Error>) {
        busy = false
        model.refreshing = false
        guard model.phase != .signingIn else { return }
        switch result {
        case .success(let r):
            model.reading = r
            model.error = nil
            model.phase = .ready
            alerts(r)
        case .failure(UsageError.signedOut): model.phase = .signedOut
        case .failure(UsageError.notInstalled): model.phase = .notInstalled
        case .failure(let e):
            if case UsageError.failed(let m) = e { model.error = m } else { model.error = "Couldn't refresh" }
            if model.reading == nil { model.phase = .loading }
        }
        draw()
    }

    func signIn() {
        model.error = nil
        model.phase = .signingIn
        claude.signIn { [weak self] ok in
            guard let self else { return }
            self.model.phase = ok ? .loading : .signedOut
            if !ok { self.model.error = "Sign-in didn't finish. Try again." }
            self.draw()
            if ok { self.refresh() }
        }
    }

    func alerts(_ r: Reading) {
        let d = UserDefaults.standard
        let old = d.data(forKey: "alerts").flatMap { try? JSONDecoder().decode(AlertState.self, from: $0) } ?? AlertState()
        let (state, due) = nextAlerts(old, percent: r.session.percent ?? 0, resetsAt: r.session.resetsAt, now: r.at)
        d.set(try? JSONEncoder().encode(state), forKey: "alerts")
        for a in due {
            switch a {
            case .reset: notify("Claude usage has reset", "Your 5-hour limit is fresh again.")
            case .threshold(let t):
                let when = r.session.resetsAt.map { " It resets at \($0.formatted(date: .omitted, time: .shortened))." } ?? ""
                notify("\(t)% of your Claude session used", "You're at \(Int((r.session.percent ?? 0).rounded()))% of the 5-hour limit.\(when)")
            }
        }
        resetTimer?.invalidate()
        if let at = r.session.resetsAt, at > Date() {
            resetTimer = Timer.scheduledTimer(withTimeInterval: at.timeIntervalSinceNow + 5, repeats: false) { [weak self] _ in self?.refresh() }
        }
    }

    func notify(_ title: String, _ body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) { done([.banner, .sound]) }
}

if CommandLine.arguments.contains("--selftest") { selfTest() }
if CommandLine.arguments.contains("--read") { print(Result { try ClaudeCode.fetch() }); exit(0) }
let app = NSApplication.shared
if let out = env["CU_RENDER"] { render(to: out) }
app.setActivationPolicy(.accessory)
let delegate = App()
app.delegate = delegate
app.run()

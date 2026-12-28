import AppKit
import Combine
import SwiftUI
import UserNotifications

func donut(_ percent: Double, color: NSColor?) -> NSImage {
    let img = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
        let ink = color ?? .black
        func arc(_ f: Double, _ ink: NSColor) {
            let p = NSBezierPath()
            p.appendArc(withCenter: NSPoint(x: 8, y: 8), radius: 5.75, startAngle: 90, endAngle: 90 - 360 * f, clockwise: true)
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

@MainActor final class App: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let model = Model(), claude = ClaudeCode(), popover = NSPopover()
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var timer: Timer?
    var unchanged = 0
    var themeWatch: AnyCancellable?
    var nextUpdateCheck = Date.distantPast

    func applicationDidFinishLaunching(_ n: Notification) {
        guard Setup.run() else { return NSApp.terminate(nil) }
        onClaude(NSWorkspace.didTerminateApplicationNotification) { NSApp.terminate(nil) }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refresh), name: NSWorkspace.didWakeNotification, object: nil)

        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageLeading
        model.act = { [weak self] in self?.perform($0) }
        popover.behavior = .transient
        themeWatch = model.$theme.sink { [popover] in popover.appearance = $0 == .standard ? nil : NSAppearance(named: .darkAqua) }
        let host = NSHostingController(rootView: PanelView(model: model))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host

        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().setNotificationCategories([UNNotificationCategory(identifier: "update", actions: [
            UNNotificationAction(identifier: "update", title: "Update Now"),
            UNNotificationAction(identifier: "auto", title: "Always Update Automatically"),
            UNNotificationAction(identifier: "skip", title: "Skip This Version")], intentIdentifiers: [])])
        #if !TESTING
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        #endif
        draw()
        refresh()
        let d = UserDefaults.standard
        if let old = d.string(forKey: "version"), old != Updater.version { notify("Claude Meter was updated", "You now have version \(Updater.version).") }
        d.set(Updater.version, forKey: "version")
    }

    func applicationWillTerminate(_ n: Notification) { claude.cancelSignIn() }

    func perform(_ action: Action) {
        switch action {
        case .refresh: refresh()
        case .signIn: signIn()
        case .submit(let code): claude.submit(code: code)
        case .update: installUpdate()
        case .checkForUpdate: checkForUpdate(asked: true)
        case .skipUpdate:
            let d = UserDefaults.standard
            d.set(model.update?.version ?? d.string(forKey: "announcedVersion"), forKey: "skippedVersion")
            model.update = nil
        case .testAlert: notify("Test notification", "Usage alerts will look like this.")
        case .cancel:
            claude.cancelSignIn()
            model.phase = .signedOut
            refresh()
        }
    }

    @objc func toggle() {
        guard let b = item.button else { return }
        if popover.isShown { return popover.performClose(nil) }
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        let window = popover.contentViewController?.view.window
        window?.makeKey()
        // With keyboard navigation on, macOS would highlight the first link. Tab still reaches it.
        window?.makeFirstResponder(nil)
        if model.error != nil || (model.reading?.at.timeIntervalSinceNow ?? -.infinity) < -15 { refresh() }
    }

    func draw() {
        guard let b = item.button else { return }
        let p = model.phase == .ready ? model.reading?.session.percent : nil
        b.image = donut(p ?? 0, color: p.flatMap(warningColor))
        b.attributedTitle = NSAttributedString(string: " " + (p.map(pct) ?? "–"), attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: p.flatMap(warningTextColor) ?? .controlTextColor])
        b.appearsDisabled = model.error != nil
        b.setAccessibilityLabel(p.map { "Claude session usage \(pct($0))" } ?? "Claude usage")
    }

    @objc func refresh() {
        guard !model.refreshing, model.phase != .signingIn else { return }
        model.refreshing = true
        Task {
            let result = await Task { try await ClaudeCode.fetch() }.result
            model.refreshing = false
            // Signing in refreshes again when it ends.
            if model.phase != .signingIn { finish(result) }
        }
    }

    /// Runs when the widget opens and once a day after that. A version is announced once, and never if it was skipped.
    func checkForUpdate(asked: Bool = false, install: Bool = false) {
        guard asked || Date() > nextUpdateCheck, !model.updating else { return }
        nextUpdateCheck = Date() + 24 * hour
        Task {
            do {
                let found = try await Updater.latest(), d = UserDefaults.standard
                if !asked, let found, found.version == d.string(forKey: "skippedVersion") { return }
                (model.update, model.updateFailed) = (found, false)
                guard let found else {
                    if asked { notify("Claude Meter is up to date", "You have the newest version, \(Updater.version).") }
                    return
                }
                if install || (model.autoUpdate && !popover.isShown) { return installUpdate() }
                if asked || d.string(forKey: "announcedVersion") != found.version {
                    d.set(found.version, forKey: "announcedVersion")
                    notify("Claude Meter \(found.version) is available", "You have \(Updater.version).", category: "update")
                }
            } catch {
                nextUpdateCheck = Date() + hour
                if asked { notify("Couldn't check for updates", "Check your internet connection and try again.") }
            }
        }
    }

    func installUpdate() {
        guard !model.updating else { return }
        // A notification can outlive the copy of the widget that sent it.
        guard let u = model.update else { return checkForUpdate(asked: true, install: true) }
        (model.updating, model.updateFailed) = (true, false)
        Task {
            // Off the main thread, so the menu bar stays responsive.
            let result = await Task.detached { try await Updater.install(u) }.result
            model.updating = false
            if case .success = result { Updater.restart() } else { model.updateFailed = true }
        }
    }

    func finish(_ result: Result<Reading, Error>) {
        switch result {
        case .success(let r):
            let same = r.session == model.reading?.session && r.others == model.reading?.others
            unchanged = same ? unchanged + 1 : 0
            model.reading = r
            model.error = nil
            model.phase = .ready
            alerts(r)
            checkForUpdate()
        case .failure(let e):
            unchanged = 0
            switch e as? UsageError {
            case .signedOut: model.phase = .signedOut
            case .notInstalled: model.phase = .notInstalled
            case .failed(let m): model.error = m
            case nil: model.error = "Couldn't refresh"
            }
        }
        draw()
        let t = Timer(timeInterval: nextRefresh(unchanged: unchanged, resetsAt: model.reading?.session.resetsAt, now: Date()), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        t.tolerance = 5
        timer?.invalidate()
        timer = t
        RunLoop.main.add(t, forMode: .common)
    }

    func signIn() {
        model.error = nil
        model.phase = .signingIn
        claude.signIn { [weak self] ok in
            guard let self else { return }
            model.phase = ok ? .loading : .signedOut
            if !ok { model.error = "Sign-in didn't finish. Try again." }
            refresh()
        }
    }

    func alerts(_ r: Reading) {
        let d = UserDefaults.standard, percent = r.session.percent ?? 0
        let old = d.data(forKey: "alerts").flatMap { try? JSONDecoder().decode(AlertState.self, from: $0) } ?? AlertState()
        let (state, due) = nextAlerts(old, percent: percent, resetsAt: r.session.resetsAt, now: r.at)
        if state != old { d.set(try? JSONEncoder().encode(state), forKey: "alerts") }
        for a in due {
            switch a {
            case .reset: notify("Claude usage has reset", "Your 5-hour limit is fresh again.")
            case .threshold(let t):
                let when = r.session.clock(now: r.at).map { " It resets at \($0)." } ?? ""
                notify("\(t)% of your Claude session used", "You're at \(pct(percent)) of the 5-hour limit.\(when)")
            }
        }
    }

    func notify(_ title: String, _ body: String, category: String = "") {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.categoryIdentifier = category
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let update = r.notification.request.content.categoryIdentifier == "update", choice = r.actionIdentifier
        DispatchQueue.main.async {
            if update { self.answer(choice) }
            done()
        }
    }

    /// The buttons on the update notification.
    func answer(_ choice: String) {
        switch choice {
        case "skip": perform(.skipUpdate)
        case "update": installUpdate()
        case "auto":
            model.autoUpdate = true
            installUpdate()
        default: if !popover.isShown { toggle() }
        }
    }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) { done([.banner, .sound]) }
}

let app = NSApplication.shared
#if TESTING
runChecks()
#endif
app.setActivationPolicy(.accessory)
let delegate = MainActor.assumeIsolated { App() }
app.delegate = delegate
app.run()

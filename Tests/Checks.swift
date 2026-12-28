import AppKit
import CryptoKit
import SwiftUI

private let env = ProcessInfo.processInfo.environment

func runChecks() {
    if CommandLine.arguments.contains("--selftest") { selfTest() }
    if CommandLine.arguments.contains("--read") {
        Task.detached { print(await Task { try await ClaudeCode.fetch() }.result); exit(0) }
        RunLoop.main.run()
    }
    if let out = env["CU_RENDER"] { render(to: out) }
}

private func sample(_ pct: Double, now: Date) -> [String: Any] {
    let f = ISO8601DateFormatter()
    let raw: [String: Any] = ["five_hour": ["utilization": pct, "resets_at": f.string(from: now.addingTimeInterval((Double(env["CU_LEFT"] ?? "4") ?? 4) * hour + 180)).replacingOccurrences(of: "Z", with: ".123456+00:00")],
            "seven_day": ["utilization": Double(env["CU_WEEK"] ?? "31") ?? 31, "resets_at": f.string(from: now.addingTimeInterval(33 * hour))],
            "seven_day_opus": NSNull(),
            "seven_day_breakdown": ["rows": [["display_name": "Claude Code", "percent": 32], ["display_name": "Other", "percent": 6],
                                             ["display_name": "Chats", "percent": 48], ["display_name": "Cowork", "percent": 14], ["display_name": "None", "percent": 0]]],
            "extra_usage": ["is_enabled": true, "used_credits": 1240.0, "monthly_limit": 5000.0, "currency": "USD"]]
    // Through JSON, so number types match what Claude Code really sends.
    return try! JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: raw)) as! [String: Any]
}

private func selfTest() -> Never {
    var bad = 0
    func check(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", name); if !ok { bad += 1 } }
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let r = UsageParser.parse(sample(3, now: now))
    check("session percent", r?.session.percent == 3)
    check("reset time with microseconds", r?.session.resetsAt == now.addingTimeInterval(4 * hour + 180))
    check("57 min elapsed", abs((r?.session.elapsed(now: now) ?? 0) - 57.0 / 300) < 0.001)
    check("week and credits rows", r?.others.map(\.title) == ["This week", "Usage credits"])
    let l = UsageParser.parse(["limits": [["group": "session", "percent": 12.0], ["group": "weekly", "percent": 40.0, "scope": ["model": ["display_name": "Opus"]]]]])
    check("row list format", l?.session.percent == 12 && l?.others.first?.title == "This week · Opus")
    check("breakdown sorted, Other last", r?.others.first?.shares.map(\.name) == ["Chats", "Claude Code", "Cowork", "Other"])
    check("colors change at 50, 80, 90", [49.9, 50, 79.9, 80, 89.9, 90].map(warningColor) == [nil, .systemYellow, .systemYellow, .systemOrange, .systemOrange, .systemRed])
    check("no 5-hour figure", UsageParser.parse([:]) == nil)

    let end = now.addingTimeInterval(hour), next = end.addingTimeInterval(5 * hour)
    var s = AlertState()
    func step(_ p: Double, _ reset: Date?, _ t: Date) -> [Alert] { let (n, a) = nextAlerts(s, percent: p, resetsAt: reset, now: t); s = n; return a }
    check("49% silent", step(49, end, now) == [])
    check("50% alerts", step(50, end, now) == [.threshold(50)])
    check("no repeat", step(60, end.addingTimeInterval(1), now) == [])
    check("jump to 91% gives one alert", step(91, end, now) == [.threshold(90)])
    check("reset alerts once", step(0, nil, end.addingTimeInterval(5)) == [.reset])
    check("then silent", step(0, nil, end.addingTimeInterval(125)) == [])
    check("re-arms", step(80, next, end.addingTimeInterval(hour)) == [.threshold(80)])
    check("old reset stays quiet", step(5, next.addingTimeInterval(20 * hour), next.addingTimeInterval(10 * hour)) == [])
    check("runs from Applications only", Setup.inApplications("/Applications/Claude Meter.app") && Setup.inApplications(NSHomeDirectory() + "/Applications/Claude Meter.app")
        && !Setup.inApplications("/Volumes/Claude Meter/Claude Meter.app") && !Setup.inApplications(NSHomeDirectory() + "/Downloads/Claude Meter.app"))
    for t in Theme.allCases {
        Model().theme = t
        check("theme \(t.name) is remembered", Model().theme == t)
    }
    UserDefaults.standard.set("gone", forKey: "theme")
    check("unknown theme falls back to Standard", Model().theme == .standard)

    check("absurd percentage is capped", UsageParser.parse(["five_hour": ["utilization": 1e300]])?.session.percent == 999)
    check("currency without cents", UsageParser.parse(["five_hour": ["utilization": 1.0], "extra_usage": ["is_enabled": true, "used_credits": 1240.0, "currency": "JPY", "decimal_places": 0]])?.others.last?.detail == "¥1,240 used")
    check("unknown limit isn't called weekly", UsageParser.parse(["five_hour": ["utilization": 1.0], "limits": [["group": "team_daily", "percent": 5.0]]])?.others.isEmpty == true)

    func answer(_ r: [String: Any]) -> String {
        do { return "\(try ClaudeCode.reading(from: r).session.percent ?? -1)" } catch UsageError.failed(let m) { return m } catch { return "\(error)" }
    }
    check("signed out", answer(["response": ["subscription_type": NSNull(), "rate_limits": NSNull()]]) == "signedOut")
    check("signed in but offline", answer(["response": ["subscription_type": "pro", "rate_limits": NSNull()]]).contains("isn't available"))
    check("error from Claude Code", answer(["error": "boom"]).contains("boom"))

    let gone = Process(), pipe = Pipe()
    gone.executableURL = URL(fileURLWithPath: "/usr/bin/true")
    gone.standardInput = pipe
    try! gone.run()
    gone.waitUntilExit()
    try? pipe.fileHandleForReading.close()
    check("survives writing to a program that quit", (try? ClaudeCode.send("x", to: pipe)) == nil)

    var tries = 0
    check("helper setup stops once it works", Setup.retry(pause: 1) { tries += 1; return tries == 2 } && tries == 2)
    tries = 0
    check("helper setup gives up after five", !Setup.retry(pause: 1) { tries += 1; return false } && tries == 5)

    check("refresh: moving 2 min, settled 5 min", nextRefresh(unchanged: 0, resetsAt: nil, now: now) == 120 && nextRefresh(unchanged: 3, resetsAt: end, now: now) == 300)
    check("refresh: right after a reset", nextRefresh(unchanged: 9, resetsAt: now.addingTimeInterval(60), now: now) == 65)
    check("refresh: past reset doesn't spin", nextRefresh(unchanged: 0, resetsAt: now.addingTimeInterval(-9), now: now) == 120)

    func found(_ tag: String, _ files: [String] = ["Claude-Meter.zip", "Claude-Meter.zip.sig"]) -> String? {
        Release(["tag_name": tag, "assets": files.map { ["name": $0, "browser_download_url": "https://example.com/\($0)"] }], newerThan: "1.9")?.version
    }
    check("newer version is found", found("v1.10") == "1.10" && found("v2.0") == "2.0")
    check("same or older version is ignored", found("v1.9") == nil && found("v1.8.5") == nil)
    check("release without a signature is ignored", found("v2.0", ["Claude-Meter.zip"]) == nil)
    let key = Curve25519.Signing.PrivateKey(), file = Data("app".utf8), pub = key.publicKey.rawRepresentation.base64EncodedString()
    let sig = Data(try! key.signature(for: file).base64EncodedString().utf8)
    check("signed file is accepted", Updater.isGenuine(file, signature: sig, key: pub))
    check("changed file is refused", !Updater.isGenuine(file + [0], signature: sig, key: pub))
    check("someone else's signature is refused", !Updater.isGenuine(file, signature: sig))

    MainActor.assumeIsolated {
        let a = App()
        a.nextUpdateCheck = .distantFuture
        a.model.update = Release(["tag_name": "v9.0", "assets": ["Claude-Meter.zip", "Claude-Meter.zip.sig"].map { ["name": $0, "browser_download_url": "file:///nowhere"] }], newerThan: "1.0")
        a.answer("skip")
        check("skip hides the update and is remembered", a.model.update == nil && UserDefaults.standard.string(forKey: "skippedVersion") == "9.0")
        UserDefaults.standard.removeObject(forKey: "skippedVersion")
        a.finish(.failure(UsageError.failed("offline")))
        check("startup error is kept for the panel", a.model.phase == .loading && a.model.error == "offline")
        a.finish(.success(r!))
        check("success clears the error", a.model.phase == .ready && a.model.error == nil && a.unchanged == 0)
        a.finish(.success(r!))
        check("same figures count as unchanged", a.unchanged == 1)
        a.model.phase = .signingIn
        a.perform(.cancel)
        check("cancelling sign-in shows no error", a.model.phase == .signedOut && a.model.error == nil)
    }
    exit(bad == 0 ? 0 : 1)
}

/// Draws the panel and menu bar donuts with sample figures, for checking the look.
private func render(to path: String) -> Never {
    let now = Date(), m = Model()
    if env["CU_PHASE"] == "signin" { m.phase = .signedOut } else if env["CU_PHASE"] == "offline" { m.error = "Usage isn't available right now" } else {
        m.reading = UsageParser.parse(sample(Double(env["CU_PCT"] ?? "3") ?? 3, now: now))
        m.phase = .ready
    }
    let themes = env["CU_THEME"].map { $0.split(separator: ",").compactMap { Theme(rawValue: String($0)) } } ?? [.standard]
    let models = themes.map { t in
        let n = Model()
        n.reading = m.reading; n.phase = m.phase; n.error = m.error
        n.theme = t
        if env["CU_UPDATE"] != nil { n.update = Release(["tag_name": "v1.3", "assets": ["Claude-Meter.zip", "Claude-Meter.zip.sig"].map { ["name": $0, "browser_download_url": "file:///nowhere"] }], newerThan: "1.2") }
        return n
    }
    let dark = env["CU_DARK"] != nil
    let strip = HStack(spacing: 18) {
        ForEach([35.0, 55, 82, 94], id: \.self) { p in
            HStack(spacing: 4) {
                Image(nsImage: donut(p, color: warningColor(p))).foregroundStyle(.primary)
                Text("\(Int(p))%").font(.system(size: 12, weight: .medium)).foregroundStyle(warningTextColor(p).map(Color.init(nsColor:)) ?? .primary)
            }
        }
    }.padding(10)
    let v = NSHostingView(rootView: VStack { strip; HStack(alignment: .top, spacing: 16) { ForEach(models.indices, id: \.self) { PanelView(model: models[$0]) } }.padding(10) }.background(Color(nsColor: .windowBackgroundColor)))
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: v.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
    w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    w.contentView = v
    v.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    exit(0)
}

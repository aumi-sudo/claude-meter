import AppKit
import SwiftUI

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

func selfTest() -> Never {
    var bad = 0
    func check(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", name); if !ok { bad += 1 } }
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let r = UsageParser.parse(sample(3, now: now), now: now)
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
    let saved = UserDefaults.standard.string(forKey: "theme")
    var dressed: [Theme] = []
    for t in Theme.allCases {
        let m = Model()
        m.themeChanged = { dressed.append($0) }
        m.theme = t
        check("theme \(t.name) is remembered", Model().theme == t)
    }
    check("panel is told about each theme", dressed == Theme.allCases)
    UserDefaults.standard.set("gone", forKey: "theme")
    check("unknown theme falls back to Standard", Model().theme == .standard)
    if let saved { UserDefaults.standard.set(saved, forKey: "theme") } else { UserDefaults.standard.removeObject(forKey: "theme") }
    exit(bad == 0 ? 0 : 1)
}

/// Draws the panel and menu bar donuts with sample figures, for checking the look.
func render(to path: String) -> Never {
    let now = Date(), m = Model()
    if env["CU_PHASE"] == "signin" { m.phase = .signedOut } else {
        m.reading = UsageParser.parse(sample(Double(env["CU_PCT"] ?? "3") ?? 3, now: now), now: now)
        m.phase = .ready
    }
    let themes = env["CU_THEME"].map { $0.split(separator: ",").compactMap { Theme(rawValue: String($0)) } } ?? [.standard]
    let models = themes.map { t in
        let n = Model()
        n.reading = m.reading; n.phase = m.phase
        n.show(t)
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

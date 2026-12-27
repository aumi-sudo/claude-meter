import Foundation

struct Share: Equatable {
    var name: String
    var percent: Double
}

struct UsageRow: Equatable {
    var title: String
    var percent: Double?
    var resetsAt: Date?
    var window: TimeInterval?
    var detail: String?
    /// What the used part was spent on; adds up to about 100.
    var shares: [Share] = []

    /// How far through the window we are, 0...1.
    func elapsed(now: Date) -> Double? {
        guard let resetsAt, let window, window > 0 else { return nil }
        let f = 1 - resetsAt.timeIntervalSince(now) / window
        return (0...1).contains(f) ? f : nil
    }
}

struct Reading: Equatable {
    var session: UsageRow
    var others: [UsageRow]
    var at: Date
}

let hour: TimeInterval = 3600, week: TimeInterval = 7 * 86400

enum UsageParser {
    static func date(_ v: Any?) -> Date? {
        if let n = v as? Double { return Date(timeIntervalSince1970: n > 1e11 ? n / 1000 : n) }
        guard var s = v as? String else { return nil }
        s = s.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        return ISO8601DateFormatter().date(from: s)
    }

    /// Reads the `rate_limits` object that Claude Code returns. Returns nil if there is no 5-hour figure.
    static func parse(_ rl: [String: Any], now: Date = Date()) -> Reading? {
        var session: UsageRow?
        var others: [UsageRow] = []

        func row(_ title: String, _ d: [String: Any], _ window: TimeInterval) -> UsageRow? {
            guard let p = (d["utilization"] ?? d["percent"]) as? Double else { return nil }
            return UsageRow(title: title, percent: p, resetsAt: date(d["resets_at"]), window: window)
        }

        for d in rl["limits"] as? [[String: Any]] ?? [] {
            let group = "\(d["group"] as? String ?? "") \(d["kind"] as? String ?? "")"
            if group.contains("session") {
                session = session ?? row("Current session", d, 5 * hour)
            } else {
                var title = "This week"
                if let scope = d["scope"] as? [String: Any] {
                    for key in ["model", "surface"] {
                        if let n = (scope[key] as? [String: Any])?["display_name"] as? String ?? scope[key] as? String {
                            title += " · \(n)"
                        }
                    }
                }
                if let r = row(title, d, week) { others.append(r) }
            }
        }
        if session == nil, let d = rl["five_hour"] as? [String: Any] { session = row("Current session", d, 5 * hour) }
        if others.isEmpty {
            for (key, title) in [("seven_day", "This week"), ("seven_day_opus", "This week · Opus"), ("seven_day_sonnet", "This week · Sonnet")] {
                if let d = rl[key] as? [String: Any], let r = row(title, d, week) { others.append(r) }
            }
        }
        if let i = others.firstIndex(where: { $0.title == "This week" }),
           let rows = (rl["seven_day_breakdown"] as? [String: Any])?["rows"] as? [[String: Any]] {
            others[i].shares = rows.compactMap { d in
                guard let n = d["display_name"] as? String, let p = d["percent"] as? Double, p > 0 else { return nil }
                return Share(name: n, percent: p)
            }.sorted { ($0.name == "Other" ? -1 : $0.percent) > ($1.name == "Other" ? -1 : $1.percent) }
        }
        if let e = rl["extra_usage"] as? [String: Any], e["is_enabled"] as? Bool == true, let used = e["used_credits"] as? Double {
            let limit = e["monthly_limit"] as? Double
            let code = e["currency"] as? String ?? "USD"
            func money(_ minor: Double) -> String { (minor / 100).formatted(.currency(code: code).locale(Locale(identifier: "en_US")).precision(.fractionLength(minor.truncatingRemainder(dividingBy: 100) == 0 ? 0 : 2))) }
            others.append(UsageRow(title: "Usage credits", percent: limit.flatMap { $0 > 0 ? used / $0 * 100 : nil },
                                   detail: limit.map { "\(money(used)) / \(money($0))" } ?? "\(money(used)) used"))
        }
        return session.map { Reading(session: $0, others: others, at: now) }
    }
}

/// Decides which notifications are due. Kept free of side effects so it can be tested.
struct AlertState: Codable, Equatable {
    var resetsAt: Date?
    var percent: Double = 0
    var fired: Int = 0
}

enum Alert: Equatable { case threshold(Int), reset }

func nextAlerts(_ old: AlertState, percent: Double, resetsAt: Date?, now: Date) -> (AlertState, [Alert]) {
    var alerts: [Alert] = []
    var fired = old.fired
    if let r = old.resetsAt, now >= r.addingTimeInterval(-60), resetsAt.map({ $0 > r.addingTimeInterval(1800) }) ?? true {
        fired = 0
        if old.percent > 0, now.timeIntervalSince(r) < 1800 { alerts.append(.reset) }
    }
    if let t = [90, 80, 50].first(where: { percent >= Double($0) }), t > fired {
        fired = t
        alerts.append(.threshold(t))
    }
    return (AlertState(resetsAt: resetsAt, percent: percent, fired: fired), alerts)
}

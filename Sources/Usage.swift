import Foundation

let hour: TimeInterval = 3600, week: TimeInterval = 7 * 86400

func pct(_ p: Double) -> String { "\(Int(p.rounded()))%" }

/// The one place the warning levels are defined. Colors, patterns and notifications all follow it.
enum Level: Int, CaseIterable {
    case normal = 0, caution = 50, high = 80, critical = 90
    init(_ percent: Double) { self = Self.allCases.last { percent >= Double($0.rawValue) } ?? .normal }
}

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

    var value: String { detail ?? percent.map(pct) ?? "" }

    /// How far through the window we are, 0...1.
    func elapsed(now: Date) -> Double? {
        guard let resetsAt, let window, window > 0 else { return nil }
        let f = 1 - resetsAt.timeIntervalSince(now) / window
        return (0...1).contains(f) ? f : nil
    }
    func resetsSoon(now: Date) -> Bool {
        resetsAt.map { Calendar.current.isDate($0, inSameDayAs: now) || $0.timeIntervalSince(now) < 12 * hour } ?? false
    }
    /// "8:30 PM", or "Tue 2:00 AM" when it's further off.
    func clock(now: Date) -> String? {
        resetsAt.map {
            let time = $0.formatted(date: .omitted, time: .shortened)
            return resetsSoon(now: now) ? time : "\($0.formatted(.dateTime.weekday(.abbreviated))) \(time)"
        }
    }
    /// "2h 5m of 5h" and "Day 6 of 7", or "2h5m/5h" and "day 6/7" when short.
    func progress(now: Date, short: Bool = false) -> String {
        guard let f = elapsed(now: now), let window else { return "" }
        if window == week { let d = min(7, Int(f * 7) + 1); return short ? "day \(d)/7" : "Day \(d) of 7" }
        let m = Int(f * window / 60), h = m < 60 ? "" : "\(m / 60)h\(short ? "" : " ")"
        return "\(h)\(m % 60)m\(short ? "/" : " of ")5h"
    }
}

struct Reading: Equatable {
    var session: UsageRow
    var others: [UsageRow]
    var at = Date()

    func age(now: Date) -> Int { max(0, Int(now.timeIntervalSince(at) / 60)) }
    func updated(now: Date) -> String { age(now: now) == 0 ? "Updated just now" : "Updated \(age(now: now)) min ago" }
}

enum UsageParser {
    private static func date(_ v: Any?) -> Date? {
        (v as? String).flatMap { ISO8601DateFormatter().date(from: $0.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)) }
    }
    private static func percent(_ v: Any?) -> Double? { (v as? Double).map { min(max($0, 0), 999) } }

    /// Reads the `rate_limits` object that Claude Code returns. Returns nil if there is no 5-hour figure.
    static func parse(_ rl: [String: Any]) -> Reading? {
        var session: UsageRow?
        var others: [UsageRow] = []

        func row(_ title: String, _ v: Any?, _ window: TimeInterval) -> UsageRow? {
            guard let d = v as? [String: Any], let p = percent(d["utilization"] ?? d["percent"]) else { return nil }
            return UsageRow(title: title, percent: p, resetsAt: date(d["resets_at"]), window: window)
        }

        for d in rl["limits"] as? [[String: Any]] ?? [] {
            let group = d["group"] as? String, scope = d["scope"] as? [String: Any]
            if group == "session" { session = session ?? row("Current session", d, 5 * hour) }
            if group == "weekly" {
                let names = ["model", "surface"].compactMap { (scope?[$0] as? [String: Any])?["display_name"] as? String ?? scope?[$0] as? String }
                others += [row((["This week"] + names).joined(separator: " · "), d, week)].compactMap { $0 }
            }
        }
        // Older answers have no list, only one entry per limit.
        session = session ?? row("Current session", rl["five_hour"], 5 * hour)
        if others.isEmpty {
            others = [("seven_day", ""), ("seven_day_opus", " · Opus"), ("seven_day_sonnet", " · Sonnet")].compactMap { row("This week\($1)", rl[$0], week) }
        }
        if let i = others.firstIndex(where: { $0.title == "This week" }),
           let rows = (rl["seven_day_breakdown"] as? [String: Any])?["rows"] as? [[String: Any]] {
            func order(_ s: Share) -> Double { s.name == "Other" ? -1 : s.percent }
            others[i].shares = rows.compactMap { d in
                guard let n = d["display_name"] as? String, let p = percent(d["percent"]), p > 0 else { return nil }
                return Share(name: n, percent: p)
            }.sorted { order($0) > order($1) }
        }
        if let e = rl["extra_usage"] as? [String: Any], e["is_enabled"] as? Bool == true, let used = e["used_credits"] as? Double {
            let limit = e["monthly_limit"] as? Double, places = e["decimal_places"] as? Int ?? 2
            func money(_ minor: Double) -> String {
                let v = minor / pow(10, Double(places))
                return v.formatted(.currency(code: e["currency"] as? String ?? "USD").locale(Locale(identifier: "en_US")).precision(.fractionLength(v == v.rounded() ? 0 : places)))
            }
            others.append(UsageRow(title: "Usage credits", percent: limit.flatMap { $0 > 0 ? percent(used / $0 * 100) : nil },
                                   detail: limit.map { "\(money(used)) / \(money($0))" } ?? "\(money(used)) used"))
        }
        return session.map { Reading(session: $0, others: others) }
    }
}

/// What was last seen, and the highest level already notified.
struct AlertState: Codable, Equatable {
    var resetsAt: Date?
    var percent: Double = 0
    var fired: Int = 0
}

enum Alert: Equatable { case threshold(Int), reset }

/// Decides which notifications are due. Kept free of side effects so it can be tested.
func nextAlerts(_ old: AlertState, percent: Double, resetsAt: Date?, now: Date) -> (AlertState, [Alert]) {
    var alerts: [Alert] = []
    var fired = old.fired
    if let r = old.resetsAt, now >= r.addingTimeInterval(-60), resetsAt.map({ $0 > r.addingTimeInterval(1800) }) ?? true {
        fired = 0
        if old.percent > 0, now.timeIntervalSince(r) < 1800 { alerts.append(.reset) }
    }
    let level = Level(percent).rawValue
    if level > fired {
        fired = level
        alerts.append(.threshold(level))
    }
    return (AlertState(resetsAt: resetsAt, percent: percent, fired: fired), alerts)
}

/// Seconds until the next refresh: 2 minutes while usage is moving, 5 once it has settled, and always right after a reset.
func nextRefresh(unchanged: Int, resetsAt: Date?, now: Date) -> TimeInterval {
    let wait: TimeInterval = unchanged < 3 ? 120 : 300
    guard let left = resetsAt?.timeIntervalSince(now), left > 0 else { return wait }
    return min(wait, left + 5)
}

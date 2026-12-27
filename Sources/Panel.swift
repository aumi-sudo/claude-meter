import SwiftUI

enum Phase: Equatable { case loading, signedOut, signingIn, notInstalled, ready }

let usagePage = URL(string: "https://claude.ai/settings/usage")!

final class Model: ObservableObject {
    @Published var phase: Phase = .loading
    @Published var reading: Reading?
    @Published var error: String?
    @Published var refreshing = false
    @Published var code = ""
    @Published var theme = Theme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .standard {
        didSet {
            if !previewing { UserDefaults.standard.set(theme.rawValue, forKey: "theme") }
            themeChanged(theme)
        }
    }
    private var previewing = false
    /// Shows a theme without saving it as the choice. Used by the render check.
    func show(_ t: Theme) { previewing = true; theme = t }
    var themeChanged: (Theme) -> Void = { _ in }
    var refresh: () -> Void = {}
    var signIn: () -> Void = {}
    var cancel: () -> Void = {}
    var submit: (String) -> Void = { _ in }
    var testAlert: () -> Void = {}
    var quit: () -> Void = {}
}

/// Same levels as the notifications. nil below the first one.
func warningColor(_ percent: Double) -> NSColor? {
    percent >= 90 ? .systemRed : percent >= 80 ? .systemOrange : percent >= 50 ? .systemYellow : nil
}
/// Yellow is too faint for text on a light menu bar, so the number only changes color from 80%.
func warningTextColor(_ percent: Double) -> NSColor? { percent >= 80 ? warningColor(percent) : nil }
func levelColor(_ percent: Double) -> Color { warningColor(percent).map(Color.init(nsColor:)) ?? .blue }

struct RowView: View {
    let row: UsageRow
    let now: Date

    var reset: String? {
        guard let d = row.resetsAt else { return row.window == 5 * hour ? "Starts with your next message" : nil }
        let time = d.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDate(d, inSameDayAs: now) || d.timeIntervalSince(now) < 12 * hour { return "Resets at \(time)" }
        return "Resets \(d.formatted(.dateTime.weekday(.abbreviated))) \(time)"
    }
    var progress: String? {
        guard let f = row.elapsed(now: now), let w = row.window else { return nil }
        if w == week { return "Day \(min(7, Int(f * 7) + 1)) of 7" }
        let m = Int(f * w / 60)
        return m < 60 ? "\(m)m of 5h" : "\(m / 60)h \(m % 60)m of 5h"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(row.title)
                Spacer()
                Text(row.detail ?? row.percent.map { "\(Int($0.rounded()))%" } ?? "").monospacedDigit().foregroundStyle(.secondary)
            }.font(.system(size: 13))
            if let p = row.percent {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(levelColor(p).opacity(0.18)).frame(height: 6)
                        Capsule().fill(levelColor(p)).frame(width: p > 0 ? max(6, g.size.width * min(p, 100) / 100) : 0, height: 6)
                        if let f = row.elapsed(now: now) {
                            Capsule().fill(.primary).frame(width: 2, height: 14).offset(x: min(g.size.width - 2, g.size.width * f))
                        }
                    }.frame(maxHeight: .infinity)
                }.frame(height: 14)
            }
            if reset != nil || progress != nil {
                HStack {
                    Text(reset ?? "")
                    Spacer()
                    Text(progress ?? "")
                }.font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if !row.shares.isEmpty {
                VStack(spacing: 5) {
                    HStack { Text("Where it went"); Spacer(); Text("Share of used") }.foregroundStyle(.secondary)
                    ForEach(row.shares, id: \.name) { s in
                        HStack {
                            Text(s.name)
                            Spacer()
                            Text("\(Int(s.percent.rounded()))%").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }.font(.system(size: 11)).padding(.top, 5)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct PanelView: View {
    @ObservedObject var model: Model
    @Environment(\.colorScheme) private var systemScheme

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { t in
            Group {
                if model.theme != .standard, model.phase == .ready, let r = model.reading {
                    RetroPanel(model: model, reading: r, now: t.date)
                } else { standard(now: t.date) }
            }
            .background(model.theme.background)
            .environment(\.colorScheme, model.theme == .standard ? systemScheme : .dark)
        }
    }

    func standard(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            content(now: now)
            if model.phase == .ready {
                Link(destination: usagePage) {
                    HStack(spacing: 4) {
                        Text("Credits and promos")
                        Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .medium))
                    }.font(.system(size: 12))
                }
            }
            Divider()
            footer(now: now)
        }
        .padding(14)
        .frame(width: 210)
    }

    @ViewBuilder func content(now: Date) -> some View {
        switch model.phase {
        case .loading:
            HStack { ProgressView().controlSize(.small); Text("Reading your usage…") }.font(.system(size: 13))
        case .signedOut:
            VStack(alignment: .leading, spacing: 10) {
                Text("Sign in to see your usage").font(.system(size: 13, weight: .medium))
                Text("This opens Claude in your default browser. Claude Code keeps the login.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Sign in with browser", action: model.signIn).buttonStyle(.borderedProminent)
                if let e = model.error { Text(e).font(.system(size: 11)).foregroundStyle(.orange) }
            }
        case .signingIn:
            VStack(alignment: .leading, spacing: 10) {
                HStack { ProgressView().controlSize(.small); Text("Finish signing in in your browser") }.font(.system(size: 13))
                Text("If the browser gives you a code, paste it here.").font(.system(size: 11)).foregroundStyle(.secondary)
                HStack {
                    TextField("Code", text: $model.code).textFieldStyle(.roundedBorder)
                    Button("Submit") { model.submit(model.code); model.code = "" }
                }
                Button("Cancel", action: model.cancel)
            }
        case .notInstalled:
            Text("Claude Code wasn't found. Open the Code tab in the Claude app once, then refresh.")
                .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
        case .ready:
            if let r = model.reading {
                VStack(alignment: .leading, spacing: 18) {
                    RowView(row: r.session, now: now)
                    ForEach(Array(r.others.enumerated()), id: \.offset) { RowView(row: $0.element, now: now) }
                }
            }
            if let e = model.error { Text(e).font(.system(size: 11)).foregroundStyle(.orange) }
        }
    }

    func footer(now: Date) -> some View {
        HStack(spacing: 10) {
            if let r = model.reading {
                let m = max(0, Int(now.timeIntervalSince(r.at) / 60))
                Text(m == 0 ? "Updated just now" : "Updated \(m) min ago").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            if model.refreshing { ProgressView().controlSize(.mini) } else {
                Button(action: model.refresh) { Image(systemName: "arrow.clockwise") }.buttonStyle(.plain).accessibilityLabel("Refresh")
            }
            SettingsMenu(model: model) { Image(systemName: "gearshape") }
        }
    }
}

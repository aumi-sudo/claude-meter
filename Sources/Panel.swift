import SwiftUI

enum Phase: Equatable { case loading, signedOut, signingIn, notInstalled, ready }

/// Opens in the Claude app, or in the browser if the app doesn't take its own links.
let usagePage: URL = {
    let inApp = URL(string: "claude://claude.ai/settings/usage")!
    return NSWorkspace.shared.urlForApplication(toOpen: inApp) == nil ? URL(string: "https://claude.ai/settings/usage")! : inApp
}()

enum Action { case refresh, signIn, cancel, submit(String), testAlert, update, skipUpdate, checkForUpdate }

final class Model: ObservableObject {
    @Published var phase: Phase = .loading
    @Published var reading: Reading?
    @Published var error: String?
    @Published var refreshing = false
    @Published var code = ""
    @Published var theme = Theme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .standard {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "theme") }
    }
    @Published var update: Release?
    @Published var updating = false
    @Published var updateFailed = false
    @Published var autoUpdate = UserDefaults.standard.bool(forKey: "autoUpdate") {
        didSet { UserDefaults.standard.set(autoUpdate, forKey: "autoUpdate") }
    }
    var act: (Action) -> Void = { _ in }
}

func warningColor(_ percent: Double) -> NSColor? {
    switch Level(percent) {
    case .normal: nil
    case .caution: .systemYellow
    case .high: .systemOrange
    case .critical: .systemRed
    }
}
/// Yellow is too faint for text on a light menu bar, so the number keeps its normal color at that level.
func warningTextColor(_ percent: Double) -> NSColor? { Level(percent) == .caution ? nil : warningColor(percent) }

struct RowView: View {
    let row: UsageRow
    let now: Date

    private var reset: String? {
        if let c = row.clock(now: now) { return "Resets \(row.resetsSoon(now: now) ? "at " : "")\(c)" }
        return row.window == 5 * hour ? "Starts with your next message" : nil
    }
    private func line(_ a: String, _ b: String) -> some View {
        HStack { Text(a); Spacer(); Text(b).monospacedDigit().foregroundStyle(.secondary) }
    }
    private func note(_ a: String, _ b: String) -> some View {
        HStack { Text(a); Spacer(); Text(b) }.font(.system(size: 11)).foregroundStyle(.secondary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            line(row.title, row.value).font(.system(size: 13))
            if let p = row.percent {
                let color = warningColor(p).map(Color.init(nsColor:)) ?? .blue
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(color.opacity(0.18)).frame(height: 6)
                        Capsule().fill(color).frame(width: p > 0 ? max(6, g.size.width * min(p, 100) / 100) : 0, height: 6)
                        if let f = row.elapsed(now: now) {
                            Capsule().fill(.primary).frame(width: 2, height: 14).offset(x: min(g.size.width - 2, g.size.width * f))
                        }
                    }.frame(maxHeight: .infinity)
                }.frame(height: 14)
            }
            if let reset { note(reset, row.progress(now: now)) }
            if !row.shares.isEmpty {
                VStack(spacing: 5) {
                    note("Where it went", "Share of used")
                    ForEach(row.shares, id: \.name) { line($0.name, pct($0.percent)) }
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
            VStack(alignment: .leading, spacing: 0) {
                if let u = model.update { updateNote(u) }
                if model.theme != .standard, model.phase == .ready, let r = model.reading {
                    RetroPanel(model: model, reading: r, now: t.date)
                } else { standard(now: t.date) }
            }
            .background(model.theme.background)
            .environment(\.colorScheme, model.theme == .standard ? systemScheme : .dark)
        }
    }

    func updateNote(_ u: Release) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(model.updating ? "Updating to \(u.version)…" : model.updateFailed ? "Couldn't update to \(u.version)" : "Version \(u.version) is available")
            if !model.updating {
                HStack {
                    if model.updateFailed { Link("Download it", destination: Updater.page) } else { Button("Update Now") { model.act(.update) } }
                    Button("Skip") { model.act(.skipUpdate) }
                }.controlSize(.small)
            }
        }.font(.system(size: 11)).padding([.top, .horizontal], 14).frame(width: 210, alignment: .leading)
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
            if model.error == nil || model.refreshing {
                HStack { ProgressView().controlSize(.small); Text("Reading your usage…") }.font(.system(size: 13))
            }
        case .signedOut:
            VStack(alignment: .leading, spacing: 10) {
                Text("Sign in to see your usage").font(.system(size: 13, weight: .medium))
                Text("This opens Claude in your default browser. Claude Code keeps the login.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Sign in with browser", action: { model.act(.signIn) }).buttonStyle(.borderedProminent)
            }
        case .signingIn:
            VStack(alignment: .leading, spacing: 10) {
                HStack { ProgressView().controlSize(.small); Text("Finish signing in in your browser") }.font(.system(size: 13))
                Text("If the browser gives you a code, paste it here.").font(.system(size: 11)).foregroundStyle(.secondary)
                HStack {
                    TextField("Code", text: $model.code).textFieldStyle(.roundedBorder)
                    Button("Submit") { model.act(.submit(model.code)); model.code = "" }
                }
                Button("Cancel", action: { model.act(.cancel) })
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
        }
        if let e = model.error {
            Text(e).font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
    }

    func footer(now: Date) -> some View {
        HStack(spacing: 10) {
            if let r = model.reading {
                Text(r.updated(now: now)).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            if model.refreshing { ProgressView().controlSize(.mini) } else {
                Button(action: { model.act(.refresh) }) { Image(systemName: "arrow.clockwise") }.buttonStyle(.plain).accessibilityLabel("Refresh")
            }
            SettingsMenu(model: model) { Image(systemName: "gearshape") }
        }
    }
}

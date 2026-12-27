import SwiftUI

enum Theme: String, CaseIterable, Identifiable {
    case standard, phosphor, dashboard, classicMac, lcd
    var id: String { rawValue }
    var name: String {
        switch self {
        case .standard: "Standard"
        case .phosphor: "Phosphor"
        case .dashboard: "Text Dashboard"
        case .classicMac: "Classic Mac"
        case .lcd: "Handheld LCD"
        }
    }
    /// The retro themes are always dark. nil means follow the system.
    var background: Color? {
        switch self {
        case .standard: nil
        case .lcd: hex(0x12171f)
        default: hex(0x1e1e1e)
        }
    }
}

func hex(_ v: Int) -> Color {
    Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
}
private func level(_ p: Double, _ normal: Color) -> Color {
    p >= 90 ? hex(0xff453a) : p >= 80 ? hex(0xff9f0a) : p >= 50 ? hex(0xffd60a) : normal
}
private func pct(_ p: Double) -> String { "\(Int(p.rounded()))%" }
private let pale = hex(0xf2f2f2)

/// Left and right text on one line. The left side gives way if space runs out.
private struct Line<A: View, B: View>: View {
    let a: A, b: B
    init(@ViewBuilder _ a: () -> A, @ViewBuilder _ b: () -> B) { self.a = a(); self.b = b() }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) { a.lineLimit(1); Spacer(minLength: 0); b.lineLimit(1).fixedSize() }
    }
}

private struct Segments: View {
    let percent: Double, now: Double?, count: Int, on: Color, off: Color
    var height: CGFloat = 9
    var body: some View {
        let lit = percent > 0 ? max(1, Int((percent / 100 * Double(count)).rounded())) : 0
        let mark = now.map { min(count - 1, Int($0 * Double(count))) }
        HStack(spacing: 2) {
            ForEach(0..<count, id: \.self) { i in
                Rectangle().fill(i == mark ? pale : i < lit ? level(percent, on) : off)
            }
        }.frame(height: height)
    }
}

private struct Blocks: View {
    let percent: Double, color: Color
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<max(1, Int((percent / 12.5).rounded())), id: \.self) { _ in Rectangle().fill(color).frame(width: 5, height: 8) }
        }
    }
}

/// Vertical stripes: `on` points drawn, `off` points skipped.
private struct Stripes: Shape {
    let on: CGFloat, off: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path(), x = r.minX
        while x < r.maxX { p.addRect(CGRect(x: x, y: r.minY, width: min(on, r.maxX - x), height: r.height)); x += on + off }
        return p
    }
}

/// Alternates visible and hidden, or stays visible with Reduce Motion on.
private struct Blink<C: View>: View {
    @ViewBuilder let content: (Bool) -> C
    var body: some View {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { content(true) } else {
            TimelineView(.periodic(from: .now, by: 0.55)) { t in content(Int(t.date.timeIntervalSinceReferenceDate / 0.55) % 2 == 0) }
        }
    }
}

struct SettingsMenu<L: View>: View {
    @ObservedObject var model: Model
    @ViewBuilder let label: () -> L
    var body: some View {
        Menu {
            Picker("Theme", selection: $model.theme) { ForEach(Theme.allCases) { Text($0.name).tag($0) } }.pickerStyle(.menu)
            Divider()
            Button("Send a test notification", action: model.testAlert)
            Button("Quit until Claude next opens", action: model.quit)
        } label: { label() }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("Settings")
    }
}

struct RetroPanel: View {
    @ObservedObject var model: Model
    let reading: Reading
    let now: Date

    private var rows: [UsageRow] { [reading.session] + reading.others }
    private var age: Int { max(0, Int(now.timeIntervalSince(reading.at) / 60)) }
    private func clock(_ r: UsageRow) -> String? {
        guard let d = r.resetsAt else { return nil }
        let time = d.formatted(date: .omitted, time: .shortened)
        return r.window == week && d.timeIntervalSince(now) >= 12 * hour ? "\(d.formatted(.dateTime.weekday(.abbreviated))) \(time)" : time
    }
    private func progress(_ r: UsageRow, short: Bool) -> String {
        guard let f = r.elapsed(now: now), let w = r.window else { return "" }
        if w == week { let d = min(7, Int(f * 7) + 1); return short ? "day \(d)/7" : "Day \(d) of 7" }
        let m = Int(f * w / 60), h = m / 60
        let t = h > 0 ? "\(h)h\(short ? "" : " ")\(m % 60)m" : "\(m)m"
        return short ? "\(t)/5h" : "\(t) of 5h"
    }
    private func title(_ r: UsageRow) -> String {
        r.title.replacingOccurrences(of: "Current session", with: "session").replacingOccurrences(of: "This week", with: "week").replacingOccurrences(of: "Usage credits", with: "credits")
    }
    private func value(_ r: UsageRow) -> String { r.detail ?? r.percent.map(pct) ?? "" }
    private func link(@ViewBuilder _ l: () -> some View) -> some View {
        Link(destination: usagePage, label: l).buttonStyle(.plain).accessibilityLabel("Credits and promos")
    }
    private func refresh(@ViewBuilder _ l: () -> some View) -> some View {
        Button(action: model.refresh, label: l).buttonStyle(.plain).accessibilityLabel("Refresh").opacity(model.refreshing ? 0.45 : 1)
    }
    @ViewBuilder private var warning: some View {
        if let e = model.error { Text(e).foregroundStyle(hex(0xff9f0a)).fixedSize(horizontal: false, vertical: true) }
    }

    var body: some View {
        Group {
            switch model.theme {
            case .phosphor, .standard: phosphor
            case .dashboard: dashboard
            case .classicMac: classicMac
            case .lcd: lcd
            }
        }
        .frame(width: 210)
    }

    // MARK: Phosphor

    private var phosphor: some View {
        let g = hex(0x62d98e), dim = hex(0x8a9a8f)
        return VStack(alignment: .leading, spacing: 3) {
            Text("$ claude --usage").foregroundStyle(g).padding(.bottom, 7)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                VStack(alignment: .leading, spacing: 3) {
                    Line { Text(title(r).uppercased()) } _: { Text(value(r)).foregroundStyle(level(r.percent ?? 0, g)) }
                    if let p = r.percent { Segments(percent: p, now: r.elapsed(now: now), count: 22, on: g, off: hex(0x343a36)).padding(.vertical, 2) }
                    if r.window != nil {
                        Line { Text(clock(r).map { "resets \($0)" } ?? "not started") } _: { Text(progress(r, short: true)) }.foregroundStyle(dim)
                    }
                    if !r.shares.isEmpty {
                        VStack(spacing: 3) {
                            ForEach(r.shares, id: \.name) { s in
                                Line { Text("> ").foregroundStyle(g) + Text(s.name.lowercased()) } _: {
                                    HStack(spacing: 4) { Blocks(percent: s.percent, color: g); Text(pct(s.percent)).frame(width: 26, alignment: .trailing) }
                                }
                            }
                        }.padding(.top, 7)
                    }
                }.padding(.bottom, 8).accessibilityElement(children: .combine)
            }
            warning
            link { Text("credits_and_promos ->").foregroundStyle(g) }
            HStack(spacing: 7) {
                Text("synced \(age)m ago")
                Spacer(minLength: 0)
                refresh { Text("[r]") }
                SettingsMenu(model: model) { Text("[*]").foregroundStyle(dim) }
            }.foregroundStyle(dim)
            HStack(spacing: 6) {
                Text("$")
                Blink { on in Rectangle().frame(width: 7, height: 12).opacity(on ? 1 : 0) }
            }.foregroundStyle(g).accessibilityHidden(true)
        }
        .font(.system(size: 11, design: .monospaced)).foregroundStyle(hex(0xd5e6da)).padding(13)
    }

    // MARK: Text dashboard

    private func box(_ name: String, @ViewBuilder _ c: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 3, content: c)
            .padding(.horizontal, 8).padding(.top, 9).padding(.bottom, 7)
            .overlay(Rectangle().stroke(hex(0x48484a), lineWidth: 1))
            .overlay(alignment: .topLeading) {
                Text(name).foregroundStyle(hex(0xb9a5f0)).padding(.horizontal, 4).background(hex(0x1e1e1e)).offset(x: 6, y: -7)
            }
            .padding(.top, 6).accessibilityElement(children: .combine)
    }

    private var dashboard: some View {
        let teal = hex(0x7cd6c0), dim = hex(0x98989d)
        func key(_ k: String) -> some View { Text(" \(k) ").foregroundStyle(pale).background(hex(0x48484a)) }
        return VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                box(title(r).lowercased()) {
                    Line { Text(value(r)).fontWeight(.medium).foregroundStyle(level(r.percent ?? 0, teal)) } _: { Text(progress(r, short: true)) }
                    if let p = r.percent { Segments(percent: p, now: r.elapsed(now: now), count: 20, on: teal, off: hex(0x3a3a3c)).padding(.vertical, 2) }
                    if r.window != nil { Line { Text("resets") } _: { Text(clock(r) ?? "not started") }.foregroundStyle(dim) }
                }
                if !r.shares.isEmpty {
                    box("by product") {
                        ForEach(r.shares, id: \.name) { s in
                            Line { Text(s.name) } _: {
                                HStack(spacing: 4) { Blocks(percent: s.percent, color: teal); Text(pct(s.percent)).frame(width: 26, alignment: .trailing) }
                            }
                        }
                    }
                }
            }
            warning
            Text("synced \(age)m ago").foregroundStyle(dim)
            HStack(spacing: 5) {
                refresh { HStack(spacing: 4) { key("R"); Text("sync") } }
                Spacer(minLength: 0)
                link { HStack(spacing: 4) { key("C"); Text("credits") } }
                Spacer(minLength: 0)
                SettingsMenu(model: model) { key("S") }
            }
        }
        .font(.system(size: 11, design: .monospaced)).foregroundStyle(hex(0xe5e5e7)).padding(13)
    }

    // MARK: Classic Mac

    private var classicMac: some View {
        let ink = hex(0xe5e5e7), line = hex(0xa1a1a6), paper = hex(0x1e1e1e)
        func stripes(_ p: Double) -> Stripes {
            p >= 90 ? Stripes(on: 4, off: 0) : p >= 80 ? Stripes(on: 3, off: 1) : p >= 50 ? Stripes(on: 2, off: 2) : Stripes(on: 1, off: 3)
        }
        var rule: some View { VStack(spacing: 2) { ForEach(0..<3, id: \.self) { _ in Rectangle().fill(hex(0x8e8e93)).frame(height: 1) } } }
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Rectangle().stroke(line, lineWidth: 1).frame(width: 9, height: 9)
                rule
                Text("Claude Meter").fixedSize()
                rule
            }.padding(.horizontal, 9).frame(height: 24)
            Rectangle().fill(line).frame(height: 1)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    VStack(spacing: 5) {
                        Line { Text(r.title) } _: {
                            if let p = r.percent, p >= 90 {
                                Blink { on in
                                    Text(value(r)).foregroundStyle(on ? paper : ink).padding(.horizontal, 4).background(on ? ink : paper)
                                }
                            } else { Text(value(r)) }
                        }
                        if let p = r.percent {
                            GeometryReader { g in
                                stripes(p).fill(ink).frame(width: g.size.width * min(p, 100) / 100, height: g.size.height)
                                if let f = r.elapsed(now: now) {
                                    Rectangle().fill(ink).frame(width: 2, height: 17).padding(.horizontal, 1).background(paper)
                                        .offset(x: min(g.size.width - 4, g.size.width * f), y: -3)
                                }
                            }.frame(height: 11).background(Rectangle().stroke(line, lineWidth: 1))
                        }
                        if r.window != nil {
                            Line { Text(clock(r).map { "Resets \($0)" } ?? "Not started") } _: { Text(progress(r, short: false)) }.foregroundStyle(line)
                        }
                    }.accessibilityElement(children: .combine)
                    if !r.shares.isEmpty {
                        VStack(spacing: 4) {
                            ForEach(r.shares, id: \.name) { s in Line { Text(s.name) } _: { Text(pct(s.percent)) } }
                        }.padding(.top, 8).overlay(alignment: .top) { Stripes(on: 1, off: 2).fill(line).frame(height: 1) }
                    }
                }
                warning
                HStack(spacing: 7) {
                    link { Text("Credits…").padding(.horizontal, 7).padding(.vertical, 3).overlay(RoundedRectangle(cornerRadius: 6).stroke(line)) }
                    refresh { Text("Refresh").foregroundStyle(paper).padding(.horizontal, 7).padding(.vertical, 3).background(ink, in: RoundedRectangle(cornerRadius: 6)) }
                    Spacer(minLength: 0)
                    SettingsMenu(model: model) { Image(systemName: "gearshape").foregroundStyle(ink) }
                }
                Text(age == 0 ? "Updated just now" : "Updated \(age) min ago").foregroundStyle(line)
            }.padding(13)
        }
        .font(.custom("Geneva", size: 11)).foregroundStyle(ink)
    }

    // MARK: Handheld LCD

    private var lcd: some View {
        let blue = hex(0x1fb6ff), dim = hex(0x5f93b5), off = hex(0x1b3043)
        return VStack(alignment: .leading, spacing: 3) {
            Text("- CLAUDE METER -").foregroundStyle(dim).frame(maxWidth: .infinity).padding(.bottom, 7)
            VStack(alignment: .leading, spacing: 3) {
                let s = reading.session, p = s.percent ?? 0
                Text("SESSION")
                HStack(alignment: .bottom) {
                    Text(String(format: "%02d%%", Int(p.rounded()))).font(.system(size: 32, weight: .medium, design: .monospaced))
                        .foregroundStyle(level(p, hex(0x5fd4ff))).fixedSize()
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 2) { Text(clock(s) == nil ? "NOT" : "RESET"); Text(clock(s) ?? "STARTED") }
                        .foregroundStyle(dim).padding(.bottom, 4)
                }
                Segments(percent: p, now: s.elapsed(now: now), count: 14, on: blue, off: off, height: 12)
            }.padding(.bottom, 9).accessibilityElement(children: .combine)
            ForEach(Array(reading.others.enumerated()), id: \.offset) { _, r in
                VStack(spacing: 3) {
                    Line { Text(title(r).uppercased()) } _: { Text(value(r)).foregroundStyle(level(r.percent ?? 0, hex(0x38c6ff))) }
                    if let p = r.percent { Segments(percent: p, now: r.elapsed(now: now), count: 14, on: blue, off: off, height: 12).padding(.vertical, 2) }
                    if r.window != nil { Line { Text((clock(r) ?? "").uppercased()) } _: { Text(progress(r, short: true).uppercased()) }.foregroundStyle(dim) }
                    if !r.shares.isEmpty {
                        VStack(spacing: 3) {
                            ForEach(r.shares, id: \.name) { s in Line { Text(s.name.uppercased()) } _: { Text(pct(s.percent)) } }
                        }.padding(.top, 7)
                    }
                }.padding(.bottom, 9).accessibilityElement(children: .combine)
            }
            warning
            HStack(spacing: 10) {
                link { Text("▶ CREDITS") }
                Spacer(minLength: 0)
                refresh { Text("SYNC") }
                SettingsMenu(model: model) { Text("SET").foregroundStyle(hex(0x38c6ff)) }
            }
            Text("SYNCED \(age)M AGO").foregroundStyle(dim)
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(hex(0x38c6ff)).padding(13)
    }
}

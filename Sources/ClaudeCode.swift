import Foundation

enum UsageError: Error { case notInstalled, signedOut, failed(String) }

/// Talks to the Claude Code program. It owns the login; this app never sees a token.
final class ClaudeCode {
    private var login: Process?
    private var loginInput: FileHandle?

    static let folder: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Claude Meter")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    /// A normal install if there is one, else the newest copy inside the Claude app's own folder.
    static func locate() -> URL? {
        let fm = FileManager.default, home = NSHomeDirectory()
        for p in ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"] where fm.isExecutableFile(atPath: p) {
            return URL(fileURLWithPath: p)
        }
        let base = "\(home)/Library/Application Support/Claude"
        var found: [(URL, Date)] = []
        for root in ["\(base)/claude-code", "\(base)/claude-code-fixed"] {
            for a in (try? fm.contentsOfDirectory(atPath: root)) ?? [] {
                let subs = [""] + ((try? fm.contentsOfDirectory(atPath: "\(root)/\(a)")) ?? []).map { "/\($0)" }
                for s in subs {
                    let p = "\(root)/\(a)\(s)/claude.app/Contents/MacOS/claude"
                    if fm.isExecutableFile(atPath: p) {
                        let d = (try? fm.attributesOfItem(atPath: p)[.modificationDate] as? Date) ?? .distantPast
                        found.append((URL(fileURLWithPath: p), d))
                    }
                }
            }
        }
        return found.max { $0.1 < $1.1 }?.0
    }

    private static func process(_ args: [String]) throws -> Process {
        guard let exe = locate() else { throw UsageError.notInstalled }
        let p = Process()
        p.executableURL = exe
        p.arguments = args
        p.currentDirectoryURL = folder
        p.environment = ["HOME": NSHomeDirectory(), "USER": NSUserName(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8"]
        p.standardError = FileHandle.nullDevice
        return p
    }

    /// Blocking; call off the main thread.
    static func fetch() throws -> Reading {
        let p = try process(["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                             "--no-session-persistence", "--strict-mcp-config", "--settings", #"{"disableAllHooks":true}"#])
        let input = Pipe(), output = Pipe()
        p.standardInput = input
        p.standardOutput = output
        try p.run()
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: killer)
        defer { killer.cancel(); try? input.fileHandleForWriting.close(); if p.isRunning { p.terminate() } }

        try input.fileHandleForWriting.write(contentsOf: Data("""
        {"type":"control_request","request_id":"init","request":{"subtype":"initialize"}}
        {"type":"control_request","request_id":"usage","request":{"subtype":"get_usage","skip_behaviors":true}}

        """.utf8))

        var buffer = Data()
        while true {
            let chunk = output.fileHandleForReading.availableData
            if chunk.isEmpty { throw UsageError.failed("Claude Code didn't answer") }
            buffer.append(chunk)
            while let nl = buffer.firstIndex(of: 10) {
                let line = Data(buffer[buffer.startIndex..<nl])
                buffer = Data(buffer[buffer.index(after: nl)...])
                guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                      let r = o["response"] as? [String: Any], r["request_id"] as? String == "usage" else { continue }
                guard let body = r["response"] as? [String: Any] else {
                    throw UsageError.failed(r["error"] as? String ?? "Unexpected answer from Claude Code")
                }
                guard let limits = body["rate_limits"] as? [String: Any] else {
                    if try isSignedIn() { throw UsageError.failed("Usage isn't available right now") }
                    throw UsageError.signedOut
                }
                // Usage figures only. Handy when a new kind of row shows up.
                if let d = try? JSONSerialization.data(withJSONObject: limits, options: [.prettyPrinted, .sortedKeys]) {
                    try? d.write(to: folder.appendingPathComponent("last-usage.json"))
                }
                guard let reading = UsageParser.parse(limits) else { throw UsageError.failed("Couldn't find the 5-hour limit") }
                return reading
            }
        }
    }

    static func isSignedIn() throws -> Bool {
        let p = try process(["auth", "status"])
        let out = Pipe()
        p.standardOutput = out
        try p.run()
        let d = out.fileHandleForReading.readDataToEndOfFile()
        return (try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["loggedIn"] as? Bool ?? false
    }

    /// Claude Code opens the default browser itself and waits for the answer.
    func signIn(done: @escaping (Bool) -> Void) {
        cancelSignIn()
        guard let p = try? Self.process(["auth", "login", "--claudeai"]) else { return done(false) }
        let input = Pipe()
        p.standardInput = input
        p.standardOutput = FileHandle.nullDevice
        p.terminationHandler = { q in
            let ok = q.terminationStatus == 0
            DispatchQueue.main.async { done(ok) }
        }
        do { try p.run() } catch { return done(false) }
        login = p
        loginInput = input.fileHandleForWriting
    }

    func submit(code: String) {
        try? loginInput?.write(contentsOf: Data((code.trimmingCharacters(in: .whitespacesAndNewlines) + "\n").utf8))
    }

    func cancelSignIn() {
        if let l = login, l.isRunning { l.terminate() }
        login = nil
        loginInput = nil
    }
}

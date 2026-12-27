import Foundation

enum UsageError: Error { case notInstalled, signedOut, failed(String) }

/// Talks to the Claude Code program. It owns the login; this app never sees a token.
final class ClaudeCode {
    private var login: Process?
    private var loginInput: Pipe?

    /// A normal install if there is one, else the newest copy inside the Claude app's own folder.
    private static func locate() -> URL? {
        let fm = FileManager.default, home = NSHomeDirectory(), base = "\(home)/Library/Application Support/Claude"
        func list(_ dir: String) -> [String] { ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).map { "\(dir)/\($0)" } }
        if let p = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"].first(where: fm.isExecutableFile) {
            return URL(fileURLWithPath: p)
        }
        return ["\(base)/claude-code", "\(base)/claude-code-fixed"].flatMap(list).flatMap { [$0] + list($0) }
            .map { "\($0)/claude.app/Contents/MacOS/claude" }.filter(fm.isExecutableFile)
            .max { a, b in
                func date(_ p: String) -> Date { (try? fm.attributesOfItem(atPath: p)[.modificationDate] as? Date) ?? .distantPast }
                return date(a) < date(b)
            }.map { URL(fileURLWithPath: $0) }
    }

    private static func process(_ args: [String]) throws -> (Process, Pipe) {
        guard let exe = locate() else { throw UsageError.notInstalled }
        let folder = URL.applicationSupportDirectory.appending(path: "Claude Meter")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let p = Process(), input = Pipe()
        p.executableURL = exe
        p.arguments = args
        p.currentDirectoryURL = folder
        p.environment = ["HOME": NSHomeDirectory(), "USER": NSUserName(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8"]
        p.standardInput = input
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        return (p, input)
    }

    /// Writing to a program that has already quit would otherwise end this app too.
    static func send(_ text: String, to pipe: Pipe) throws {
        let f = pipe.fileHandleForWriting
        _ = fcntl(f.fileDescriptor, F_SETNOSIGPIPE, 1)
        try f.write(contentsOf: Data((text + "\n").utf8))
    }

    static func fetch() async throws -> Reading {
        let (p, input) = try process(["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                                      "--no-session-persistence", "--strict-mcp-config", "--settings", #"{"disableAllHooks":true}"#])
        let output = Pipe()
        p.standardOutput = output
        try p.run()
        let limit = DispatchWorkItem { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: limit)
        defer { limit.cancel(); if p.isRunning { p.terminate() } }

        try send(#"{"type":"control_request","request_id":"init","request":{"subtype":"initialize"}}"#, to: input)
        try send(#"{"type":"control_request","request_id":"usage","request":{"subtype":"get_usage","skip_behaviors":true}}"#, to: input)
        for try await line in output.fileHandleForReading.bytes.lines {
            guard let o = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let r = o["response"] as? [String: Any], r["request_id"] as? String == "usage" else { continue }
            return try reading(from: r)
        }
        throw UsageError.failed("Claude Code didn't answer")
    }

    static func reading(from r: [String: Any]) throws -> Reading {
        guard let body = r["response"] as? [String: Any] else {
            throw UsageError.failed(r["error"] as? String ?? "Unexpected answer from Claude Code")
        }
        guard let limits = body["rate_limits"] as? [String: Any] else {
            throw body["subscription_type"] is String ? UsageError.failed("Usage isn't available right now") : .signedOut
        }
        guard let reading = UsageParser.parse(limits) else { throw UsageError.failed("Couldn't find the 5-hour limit") }
        return reading
    }

    /// Claude Code opens the default browser itself and waits for the answer.
    func signIn(done: @escaping (Bool) -> Void) {
        cancelSignIn()
        guard let (p, input) = try? Self.process(["auth", "login", "--claudeai"]) else { return done(false) }
        p.terminationHandler = { q in DispatchQueue.main.async { if self.login === q { done(q.terminationStatus == 0) } } }
        (login, loginInput) = (p, input)
        do { try p.run() } catch { cancelSignIn(); done(false) }
    }

    func submit(code: String) {
        if let loginInput { try? Self.send(code.trimmingCharacters(in: .whitespacesAndNewlines), to: loginInput) }
    }

    /// Forgets the attempt first, so stopping it isn't reported as a failure.
    func cancelSignIn() {
        let old = login
        (login, loginInput) = (nil, nil)
        if let old, old.isRunning { old.terminate() }
    }
}

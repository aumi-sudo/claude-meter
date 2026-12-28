import AppKit
import CryptoKit

/// A newer version on GitHub, with its signed download.
struct Release: Equatable {
    let version: String, zip: URL, signature: URL

    /// nil unless it is newer than `current` and has both files.
    init?(_ json: [String: Any], newerThan current: String) {
        func asset(_ name: String) -> URL? {
            ((json["assets"] as? [[String: Any]])?.first { $0["name"] as? String == name }?["browser_download_url"] as? String).flatMap(URL.init)
        }
        guard let tag = json["tag_name"] as? String, let zip = asset("Claude-Meter.zip"), let signature = asset("Claude-Meter.zip.sig") else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard version.compare(current, options: .numeric) == .orderedDescending else { return nil }
        (self.version, self.zip, self.signature) = (version, zip, signature)
    }
}

/// Finds and installs updates. Only files signed with the developer's private key are accepted, wherever they came from.
enum Updater {
    static let feed = URL(string: "https://api.github.com/repos/aumi-sudo/claude-meter/releases/latest")!
    static let page = URL(string: "https://github.com/aumi-sudo/claude-meter/releases/latest")!
    static let publicKey = "bIdBfZ96ZMs0+fwjvEdZOdWNQsSTJII2UG2CCw5I110="
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

    private static func get(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession(configuration: .ephemeral).data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode ?? 200 == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    static func latest() async throws -> Release? {
        guard let json = try JSONSerialization.jsonObject(with: await get(feed)) as? [String: Any] else { throw URLError(.cannotParseResponse) }
        return Release(json, newerThan: version)
    }

    static func isGenuine(_ file: Data, signature: Data, key: String = publicKey) -> Bool {
        guard let k = Data(base64Encoded: key), let key = try? Curve25519.Signing.PublicKey(rawRepresentation: k),
              let s = Data(base64Encoded: signature) else { return false }
        return key.isValidSignature(s, for: file)
    }

    /// Swaps this app for the new version. The running copy keeps working until it is restarted.
    static func install(_ r: Release) async throws {
        let file = try await get(r.zip)
        guard isGenuine(file, signature: try await get(r.signature)) else { throw CocoaError(.fileReadCorruptFile) }
        let fm = FileManager.default, app = Bundle.main.bundleURL
        let folder = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? fm.removeItem(at: folder) }
        let zip = folder.appending(path: "update.zip"), new = folder.appending(path: "Claude Meter.app")
        try file.write(to: zip)
        guard Setup.tool("/usr/bin/ditto", "-x", "-k", zip.path, folder.path), Setup.tool("/usr/bin/codesign", "--verify", "--deep", "--strict", new.path),
              let info = NSDictionary(contentsOf: new.appending(path: "Contents/Info.plist")),
              // An older signed version can't be passed off as a new one.
              info["CFBundleShortVersionString"] as? String == r.version,
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else { throw CocoaError(.fileReadCorruptFile) }
        _ = try fm.replaceItemAt(app, withItemAt: new)
    }

    /// Opens the new version, which closes this one and refreshes the helper.
    static func restart() {
        let c = NSWorkspace.OpenConfiguration()
        c.activates = false
        c.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: c) { _, error in
            if error == nil { DispatchQueue.main.async { NSApp.terminate(nil) } }
        }
    }
}

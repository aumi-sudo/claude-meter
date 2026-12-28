import CryptoKit
import Foundation

// sign new KEYFILE        makes a private key (never commit it)
// sign public KEYFILE     prints the matching public key, for Sources/Updater.swift
// sign file KEYFILE FILE  writes FILE.sig
let a = CommandLine.arguments, key = URL(fileURLWithPath: a[2])
func load() throws -> Curve25519.Signing.PrivateKey {
    let text = try String(contentsOf: key, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    return try .init(rawRepresentation: Data(base64Encoded: text) ?? Data())
}
switch a[1] {
case "new":
    guard !FileManager.default.fileExists(atPath: key.path) else { fatalError("A key is already there") }
    let text = Curve25519.Signing.PrivateKey().rawRepresentation.base64EncodedString()
    guard FileManager.default.createFile(atPath: key.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]) else { fatalError("Couldn't save the key") }
case "public": print(try load().publicKey.rawRepresentation.base64EncodedString())
case "file":
    let sig = try load().signature(for: Data(contentsOf: URL(fileURLWithPath: a[3])))
    try Data(sig.base64EncodedString().utf8).write(to: URL(fileURLWithPath: a[3] + ".sig"))
default: fatalError("Unknown command")
}

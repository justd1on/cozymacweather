#!/usr/bin/env swift
// CozyMacWeather license tool — Ed25519 signed, offline-verifiable license keys.
//
//   swift scripts/license-tool.swift keygen          # once: creates ~/.config/cozymacweather/license-private-key, prints the public key
//   swift scripts/license-tool.swift sign <order-id> # prints a license key + activation link for one purchase
//
// The private key must never ship, be committed or sit inside a web root. The checkout backend signs the same way,
// e.g. PHP: sodium_crypto_sign_detached($orderId, sodium_crypto_sign_secretkey(sodium_crypto_sign_seed_keypair($seed))).
import CryptoKit
import Foundation

// Kept outside the project (which lives in a web server's document root) so it can never be served or deployed.
let secretPath = ProcessInfo.processInfo.environment["CMW_LICENSE_KEY_PATH"].map { URL(fileURLWithPath: $0) }
    ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/cozymacweather/license-private-key")

func base64URL(_ data: Data) -> String {
    data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let args = CommandLine.arguments.dropFirst()
switch args.first {
case "keygen":
    guard !FileManager.default.fileExists(atPath: secretPath.path) else {
        fail("Refusing to overwrite existing key at \(secretPath.path)")
    }
    let key = Curve25519.Signing.PrivateKey()
    try FileManager.default.createDirectory(at: secretPath.deletingLastPathComponent(), withIntermediateDirectories: true,
                                            attributes: [.posixPermissions: 0o700])
    try key.rawRepresentation.base64EncodedString().write(to: secretPath, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: secretPath.path)
    print("Private key (seed) saved to \(secretPath.path) — keep it secret, store it in the backend's env.")
    print("Public key for LicenseManager.publicKey:")
    print(key.publicKey.rawRepresentation.base64EncodedString())

case "sign":
    guard let orderID = args.dropFirst().first, !orderID.isEmpty else { fail("usage: sign <order-id>") }
    guard let seed = try? String(contentsOf: secretPath, encoding: .utf8),
          let raw = Data(base64Encoded: seed.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
        fail("No private key at \(secretPath.path) — run keygen first")
    }
    let payload = Data(orderID.utf8)
    let license = "CMW1-\(base64URL(payload)).\(base64URL(try key.signature(for: payload)))"
    print(license)
    print("cozymacweather://activate?key=\(license)")

default:
    fail("usage: license-tool.swift keygen | sign <order-id>")
}

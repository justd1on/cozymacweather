import AppKit
import CryptoKit
import Observation

/// Freemium state. The Rain theme is free; everything else needs CozyMacWeather Unlimited
/// ($1 for the first month, then $5/month). `isPro` means Unlimited.
///
/// Licenses are Ed25519-signed keys (`CMW1-<base64url order id>.<base64url signature>`) verified offline against the
/// public key below, so activation never needs a server round-trip and the checkout backend stays fully decoupled:
/// it only has to sign the order id (see scripts/license-tool.swift).
@MainActor @Observable
final class LicenseManager {
    static let shared = LicenseManager()

    /// Checkout page. Placeholder until the payment provider is set up; its success page should link to
    /// `cozymacweather://activate?key=…`.
    static let checkoutURL = URL(string: "https://cozymacweather.com/buy")!
    static let priceTerms = "$1 for your first month, then $5/month. Cancel anytime."
    private static let publicKey = "8SJEKGPCR9WG5JG/LcpTBfKgmaP41MxcDMQfCdJRS2k="
    private static let storageKey = "licenseKey"

    private(set) var licenseKey: String?

    #if DEBUG
    /// Development override for the Pro switch in the popover; nil = use the real license.
    var debugOverride: Bool? {
        didSet { UserDefaults.standard.set(debugOverride, forKey: "debugProOverride") }
    }
    #endif

    var isPro: Bool {
        #if DEBUG
        if let debugOverride { return debugOverride }
        #endif
        return licenseKey != nil
    }

    private init() {
        let stored = UserDefaults.standard.string(forKey: Self.storageKey)
        licenseKey = stored.flatMap { Self.isValid($0) ? $0 : nil }
        #if DEBUG
        debugOverride = UserDefaults.standard.object(forKey: "debugProOverride") as? Bool
        #endif
    }

    /// Activates Pro if `key` carries a valid signature. Returns whether it did.
    @discardableResult
    func activate(key: String) -> Bool {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValid(key) else { return false }
        licenseKey = key
        UserDefaults.standard.set(key, forKey: Self.storageKey)
        return true
    }

    func deactivate() {
        licenseKey = nil
        UserDefaults.standard.removeObject(forKey: Self.storageKey)
    }

    /// Handles `cozymacweather://activate?key=…`. Returns true when the URL was an activation link.
    func handle(_ url: URL) -> Bool {
        guard url.scheme == "cozymacweather", url.host == "activate",
              let key = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "key" })?.value else { return false }
        return activate(key: key)
    }

    func openCheckout() {
        NSWorkspace.shared.open(Self.checkoutURL)
    }

    static func isValid(_ key: String) -> Bool {
        guard key.hasPrefix("CMW1-") else { return false }
        let parts = key.dropFirst(5).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let payload = Data(base64URL: parts[0]), !payload.isEmpty,
              let signature = Data(base64URL: parts[1]),
              let raw = Data(base64Encoded: publicKey),
              let verifier = try? Curve25519.Signing.PublicKey(rawRepresentation: raw) else { return false }
        return verifier.isValidSignature(signature, for: payload)
    }
}

private extension Data {
    init?(base64URL: Substring) {
        var s = base64URL.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        s += String(repeating: "=", count: (4 - s.count % 4) % 4)
        self.init(base64Encoded: s)
    }
}

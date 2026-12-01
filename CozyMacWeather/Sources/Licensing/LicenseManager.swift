import AppKit
import CryptoKit
import Observation

/// Freemium state. The Rain theme is free; everything else needs CozyMacWeather Unlimited
/// ($5 for the first month, then $10/month). `isPro` means Unlimited.
///
/// Two kinds of license keys:
/// - **Polar** (the subscription, sold through polar.sh): checked online against Polar's license-key API at launch and
///   every 12 hours, so a cancelled subscription locks the app again. Offline it keeps working for 14 days after the
///   last successful check.
/// - **CMW1** Ed25519-signed keys (`CMW1-<base64url order id>.<base64url signature>`), verified offline against the
///   public key below — for support and giveaways (see scripts/license-tool.swift).
/// Polar's organization id and API host come from Info.plist (`PolarOrganizationID`, `PolarAPIBase`).
@MainActor @Observable
final class LicenseManager {
    static let shared = LicenseManager()

    /// Checkout page. Placeholder until the payment provider is set up; its success page should link to
    /// `cozymacweather://activate?key=…`.
    static let checkoutURL = URL(string: "https://cozymacweather.com/buy")!
    private static let lastCheckKey = "licenseLastVerified"
    private static let graceDays: Double = 14
    private static var organizationID: String? { Bundle.main.object(forInfoDictionaryKey: "PolarOrganizationID") as? String }
    private static var apiBase: String { Bundle.main.object(forInfoDictionaryKey: "PolarAPIBase") as? String ?? "https://api.polar.sh" }
    static let priceTerms = "$5 for your first month, then $10/month. Cancel anytime."
    private static let publicKey = "8SJEKGPCR9WG5JG/LcpTBfKgmaP41MxcDMQfCdJRS2k="
    private static let storageKey = "licenseKey"

    private(set) var licenseKey: String?
    /// Why the last key was turned down (shown under the key field), nil when fine.
    private(set) var problem: String?
    /// A Polar key is being checked right now.
    private(set) var checking = false
    private var timer: Timer?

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
        licenseKey = stored.flatMap { Self.isValid($0) || Self.isPolar($0) ? $0 : nil }
        if let key = licenseKey, Self.isPolar(key) {
            // within the grace period it counts at once; the check below confirms (or revokes) it
            let last = UserDefaults.standard.double(forKey: Self.lastCheckKey)
            if Date().timeIntervalSince1970 - last > Self.graceDays * 86400 { licenseKey = nil; pendingKey = key }
            Task { await self.verify(key) }
        }
        let t = Timer(timeInterval: 12 * 3600, repeats: true) { _ in
            Task { @MainActor in
                if let key = LicenseManager.shared.licenseKey ?? LicenseManager.shared.pendingKey, Self.isPolar(key) {
                    await LicenseManager.shared.verify(key)
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        #if DEBUG
        debugOverride = UserDefaults.standard.object(forKey: "debugProOverride") as? Bool
        #endif
    }

    /// A stored Polar key past its offline grace period, waiting for a successful check.
    private var pendingKey: String?

    /// Activates Unlimited with `key`. A signed CMW1 key unlocks at once; a Polar key is checked online first
    /// (`checking`, then `isPro` or `problem`). Returns false when the key can't be right at all.
    @discardableResult
    func activate(key: String) -> Bool {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        problem = nil
        if Self.isValid(key) {
            licenseKey = key
            UserDefaults.standard.set(key, forKey: Self.storageKey)
            return true
        }
        guard Self.isPolar(key) else { problem = "That doesn't look like a CozyMacWeather license key."; return false }
        Task { await verify(key, fresh: true) }
        return true
    }

    func deactivate() {
        licenseKey = nil
        pendingKey = nil
        UserDefaults.standard.removeObject(forKey: Self.storageKey)
        UserDefaults.standard.removeObject(forKey: Self.lastCheckKey)
    }

    private struct Validation: Decodable { let status: String?; let expires_at: String? }

    /// Asks Polar whether `key` is still granted. Network trouble keeps what we have (the grace period covers it).
    func verify(_ key: String, fresh: Bool = false) async {
        guard let org = Self.organizationID, !org.isEmpty, let url = URL(string: Self.apiBase + "/v1/customer-portal/license-keys/validate") else {
            if fresh { problem = "License checking isn't set up in this build yet." }
            return
        }
        checking = true
        defer { checking = false }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["key": key, "organization_id": org])
        guard let (data, response) = try? await URLSession.shared.data(for: request), let http = response as? HTTPURLResponse else {
            if fresh { problem = "Couldn't reach the license server. Check your internet connection and try again." }
            return
        }
        let result = try? JSONDecoder().decode(Validation.self, from: data)
        let expired = result?.expires_at.flatMap { ISO8601DateFormatter().date(from: $0) }.map { $0 < Date() } ?? false
        if http.statusCode == 200, result?.status == "granted", !expired {
            licenseKey = key
            pendingKey = nil
            problem = nil
            UserDefaults.standard.set(key, forKey: Self.storageKey)
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)
        } else if (400..<500).contains(http.statusCode) || result?.status != nil {
            // not found, revoked (subscription ended) or disabled: locked again
            if licenseKey == key || pendingKey == key || fresh { deactivate() }
            problem = fresh ? "This license key isn't active. If your subscription ended, you can renew it on the website." :
                "Your CozyMacWeather Unlimited subscription has ended."
        }
    }

    /// What Polar's keys look like: anything long enough that isn't one of ours (Polar lets the prefix be set).
    static func isPolar(_ key: String) -> Bool {
        !key.hasPrefix("CMW1-") && key.count >= 16 && key.count <= 128 && !key.contains(" ")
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

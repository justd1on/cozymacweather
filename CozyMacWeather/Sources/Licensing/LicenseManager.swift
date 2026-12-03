import AppKit
import CryptoKit
import Observation

/// Freemium state. The Rain theme is free; everything else needs CozyMacWeather Unlimited
/// ($5 for the first month, then $10/month). `isPro` means Unlimited.
///
/// Two kinds of license keys:
/// - **Polar** (the subscription, sold through polar.sh): checked online against Polar's license-key API at launch and
///   every 12 hours, so a cancelled subscription locks the app again. Offline it keeps working for 14 days after the
///   last successful check. A **Family Pack** key (its Polar benefit limits activations to 5) also takes one of its
///   5 seats on this Mac: activated once (the activation id is kept), validated with it, released on "Remove License".
/// - **CMW1** Ed25519-signed keys (`CMW1-<base64url order id>.<base64url signature>`), verified offline against the
///   public key below — for support and giveaways (see scripts/license-tool.swift).
/// Polar's organization id and API host come from Info.plist (`PolarOrganizationID`, `PolarAPIBase`).
@MainActor @Observable
final class LicenseManager {
    static let shared = LicenseManager()

    /// Checkout pages (the website forwards to Polar; its thanks page links to `cozymacweather://activate?key=…`).
    static let checkoutURL = URL(string: "https://www.cozymacweather.com/buy")!
    static let familyCheckoutURL = URL(string: "https://www.cozymacweather.com/buy?plan=family")!
    /// This Mac's seat on a Family Pack key: ["key": …, "id": activation id].
    private static let activationKey = "polarActivation"
    private static let familyKey = "licenseIsFamily"
    private static let lastCheckKey = "licenseLastVerified"
    private static let graceDays: Double = 14
    private static var organizationID: String? { Bundle.main.object(forInfoDictionaryKey: "PolarOrganizationID") as? String }
    static let priceTerms = "$5 for your first month, then $10/month. Cancel anytime."
    static let familyTerms = "$10 for your first month, then $20/month. One key for up to 5 Macs."
    private static let publicKey = "8SJEKGPCR9WG5JG/LcpTBfKgmaP41MxcDMQfCdJRS2k="
    private static let storageKey = "licenseKey"

    private(set) var licenseKey: String?
    /// Why the last key was turned down (shown under the key field), nil when fine.
    private(set) var problem: String?
    /// A Polar key is being checked right now.
    private(set) var checking = false
    /// The key is a Family Pack one (shared by up to 5 Macs).
    private(set) var isFamily = UserDefaults.standard.bool(forKey: "licenseIsFamily")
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

    /// Removes the license from this Mac; a Family Pack seat is given back so another Mac can use it.
    func deactivate() {
        if let seat = UserDefaults.standard.dictionary(forKey: Self.activationKey) as? [String: String],
           let key = seat["key"], let id = seat["id"], let org = Self.organizationID {
            Task.detached { _ = await Self.post("deactivate", ["key": key, "organization_id": org, "activation_id": id]) }
        }
        UserDefaults.standard.removeObject(forKey: Self.activationKey)
        isFamily = false
        UserDefaults.standard.removeObject(forKey: Self.familyKey)
        licenseKey = nil
        pendingKey = nil
        UserDefaults.standard.removeObject(forKey: Self.storageKey)
        UserDefaults.standard.removeObject(forKey: Self.lastCheckKey)
    }

    private struct Validation: Decodable {
        let status: String?
        let expires_at: String?
        let limit_activations: Int?
    }
    private struct Activation: Decodable { let id: String }

    /// This Mac's Family Pack seat for `key`, if it has one.
    private static func seat(for key: String) -> String? {
        guard let seat = UserDefaults.standard.dictionary(forKey: activationKey) as? [String: String], seat["key"] == key else { return nil }
        return seat["id"]
    }

    /// POSTs JSON to Polar's public license-key API (`validate`, `activate`, `deactivate`); nil when offline.
    nonisolated private static func post(_ action: String, _ body: [String: String]) async -> (Data, Int)? {
        let base = Bundle.main.object(forInfoDictionaryKey: "PolarAPIBase") as? String ?? "https://api.polar.sh"
        guard let url = URL(string: base + "/v1/customer-portal/license-keys/" + action) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, response) = try? await URLSession.shared.data(for: request), let http = response as? HTTPURLResponse else { return nil }
        return (data, http.statusCode)
    }

    /// The name this Mac shows under the key's activations in the customer's Polar account.
    private static var macName: String {
        let name = Host.current().localizedName ?? ""
        return name.isEmpty ? "Mac" : String(name.prefix(100))
    }

    /// Asks Polar whether `key` is still granted. Network trouble keeps what we have (the grace period covers it).
    func verify(_ key: String, fresh: Bool = false) async {
        guard let org = Self.organizationID, !org.isEmpty else {
            if fresh { problem = "License checking isn't set up in this build yet." }
            return
        }
        checking = true
        defer { checking = false }
        let seat = Self.seat(for: key)
        var body = ["key": key, "organization_id": org]
        if let seat { body["activation_id"] = seat }
        guard let (data, status) = await Self.post("validate", body) else {
            if fresh { problem = "Couldn't reach the license server. Check your internet connection and try again." }
            return
        }
        let result = try? JSONDecoder().decode(Validation.self, from: data)
        let expired = result?.expires_at.flatMap { ISO8601DateFormatter().date(from: $0) }.map { $0 < Date() } ?? false
        if status == 200, result?.status == "granted", !expired {
            let family = result?.limit_activations != nil
            if family, seat == nil {
                // A Family Pack key: this Mac takes one of its seats.
                guard let (data, status) = await Self.post("activate", ["key": key, "organization_id": org, "label": Self.macName]) else {
                    if fresh { problem = "Couldn't reach the license server. Check your internet connection and try again." }
                    return
                }
                guard status == 200, let activation = try? JSONDecoder().decode(Activation.self, from: data) else {
                    // Only clear state for the key we actually hold — never a different key someone is trying to activate
                    // (a stray cozymacweather://activate link must not be able to wipe a valid license).
                    if licenseKey == key || pendingKey == key { deactivate() }
                    problem = "This key is already used on \(result?.limit_activations ?? 5) Macs. Remove the license on one of them "
                        + "(Settings → License), or free up a Mac in your Polar account (the link is in your receipt email)."
                    return
                }
                UserDefaults.standard.set(["key": key, "id": activation.id], forKey: Self.activationKey)
            }
            isFamily = family
            UserDefaults.standard.set(family, forKey: Self.familyKey)
            licenseKey = key
            pendingKey = nil
            problem = nil
            UserDefaults.standard.set(key, forKey: Self.storageKey)
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)
        } else if seat != nil, status == 404 {
            // This Mac's seat was removed (in the Polar account): try to take a seat again, if one is free.
            UserDefaults.standard.removeObject(forKey: Self.activationKey)
            checking = false
            await verify(key, fresh: fresh)
        } else if (400..<500).contains(status) || result?.status != nil {
            // not found, revoked (subscription ended) or disabled: locked again — but only the key we hold, so a bad
            // key handed to us (e.g. via a cozymacweather://activate link) can't deactivate a working license.
            if licenseKey == key || pendingKey == key { deactivate() }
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

    func openCheckout(family: Bool = false) {
        NSWorkspace.shared.open(family ? Self.familyCheckoutURL : Self.checkoutURL)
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

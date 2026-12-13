import Foundation

/// The AI services whose plan limits the AI usage widget shows.
public enum AIProvider: String, CaseIterable, Sendable {
    case claude
    case chatGPT

    public var name: String {
        switch self {
        case .claude: "Claude"
        case .chatGPT: "ChatGPT"
        }
    }
}

/// One rolling limit, such as the 5-hour or the weekly window.
public struct UsageWindow: Equatable, Sendable {
    public var label: String
    /// 0 to 100.
    public var usedPercent: Double
    public var resetsAt: Date?

    public init(label: String, usedPercent: Double, resetsAt: Date?) {
        self.label = label
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
    }

    public var leftPercent: Double { max(0, min(100, 100 - usedPercent)) }

    /// "5 hours", "Week", "3 days".
    public static func label(forSeconds seconds: Int) -> String {
        switch seconds {
        case 604_800: return "Week"
        case 86_400: return "Day"
        case ..<86_400:
            let hours = Int((Double(seconds) / 3600).rounded())
            return hours == 1 ? "1 hour" : "\(hours) hours"
        default:
            let days = Int((Double(seconds) / 86_400).rounded())
            return "\(days) days"
        }
    }
}

/// Color bands for how much of a window is left.
public enum UsageLevel: Equatable, Sendable {
    /// 50% or more left.
    case plenty
    /// Under 50% left.
    case getting
    /// Under 20% left: also shown in the notch.
    case low

    public static let lowThreshold: Double = 20

    public init(leftPercent: Double) {
        if leftPercent < Self.lowThreshold { self = .low }
        else if leftPercent < 50 { self = .getting }
        else { self = .plenty }
    }
}

public struct ProviderUsage: Equatable, Sendable {
    public var provider: AIProvider
    /// "Pro", "Max", "Plus".
    public var plan: String?
    public var windows: [UsageWindow]
    /// Limit resets banked on the account (ChatGPT), if any.
    public var resetCredits: Int?
    public var fetchedAt: Date

    public init(provider: AIProvider, plan: String?, windows: [UsageWindow], resetCredits: Int? = nil, fetchedAt: Date) {
        self.provider = provider
        self.plan = plan
        self.windows = windows
        self.resetCredits = resetCredits
        self.fetchedAt = fetchedAt
    }
}

public enum AIUsageError: LocalizedError, Equatable, Sendable {
    /// No sign-in on this Mac, or one that was signed out.
    case signedOut(AIProvider)
    /// The saved sign-in has expired. The provider's own app renews it when it's next used.
    case expired(AIProvider)
    /// The provider turned the sign-in down.
    case rejected(AIProvider)
    case badResponse(AIProvider, String)
    /// Claude Code's Keychain item couldn't be read.
    case keychain(String)

    public var errorDescription: String? {
        switch self {
        case .signedOut(.claude): "Not signed in to Claude Code. Run claude in Terminal and type /login."
        case .signedOut(.chatGPT): "Not signed in to Codex. Run codex in Terminal and sign in with ChatGPT."
        case .expired(.claude), .rejected(.claude): "Claude Code's sign-in has expired. Open Claude Code once to renew it."
        case .expired(.chatGPT), .rejected(.chatGPT): "Codex's sign-in has expired. Open Codex once to renew it."
        case .badResponse(let provider, let detail): "\(provider.name) sent usage Continent can't read (\(detail))."
        case .keychain(let detail): "Couldn't read Claude Code's sign-in from the Keychain (\(detail))."
        }
    }
}

private func plan(_ raw: String?) -> String? {
    guard let raw, !raw.isEmpty else { return nil }
    return raw.prefix(1).uppercased() + raw.dropFirst()
}

private func object(_ data: Data, _ provider: AIProvider) throws -> [String: Any] {
    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw AIUsageError.badResponse(provider, "not JSON")
    }
    return json
}

private func number(_ value: Any?) -> Double? {
    (value as? NSNumber)?.doubleValue
}

// MARK: - Claude

/// Claude's plan limits, as Claude Code's /usage shows them. Uses Claude Code's own sign-in,
/// which it keeps in the login Keychain under "Claude Code-credentials", read through
/// `/usr/bin/security` (see `securityToolArguments`).
///
/// The usage endpoint isn't a public API. The request format was checked against the live
/// server (it answers 401 to a stale token); the success format follows what /usage reads,
/// and couldn't be checked here while Claude Code was signed out.
public enum ClaudeUsageAPI {
    public static let url = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    public static let betaHeader = "oauth-2025-04-20"
    public static let keychainService = "Claude Code-credentials"

    public struct Credentials: Equatable, Sendable {
        public var accessToken: String
        public var plan: String?
        public var expiresAt: Date?

        public init(accessToken: String, plan: String?, expiresAt: Date? = nil) {
            self.accessToken = accessToken
            self.plan = plan
            self.expiresAt = expiresAt
        }

        public func isUsable(at now: Date) -> Bool { expiresAt.map { $0 > now } ?? true }
    }

    /// Arguments for `/usr/bin/security` that print the item's JSON. Continent reads through
    /// Apple's tool, not SecItemCopyMatching: Claude Code rewrites the item with that tool each
    /// time it renews its sign-in, which resets the item's access list to Apple's tools only.
    /// A direct read would then stop and ask for the login password every few hours.
    public static let securityToolArguments = ["find-generic-password", "-s", keychainService, "-w"]

    /// `security`'s exit status when no item matches.
    public static let securityToolNotFound: Int32 = 44

    /// The item's JSON from `security`'s output, or why there isn't one.
    public static func keychainItem(securityOutput: Data, status: Int32, errorOutput: String) throws -> Data {
        if status == securityToolNotFound { throw AIUsageError.signedOut(.claude) }
        guard status == 0 else {
            let detail = errorOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            throw AIUsageError.keychain(detail.isEmpty ? "security exited with \(status)" : detail)
        }
        let trimmed = String(decoding: securityOutput, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AIUsageError.signedOut(.claude) }
        return Data(trimmed.utf8)
    }

    /// Reads the Keychain item's JSON. Throws instead of returning a token that would be refused.
    public static func credentials(fromKeychainItem data: Data, now: Date = .now) throws -> Credentials {
        let json = try object(data, .claude)
        guard let oauth = json["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty
        else { throw AIUsageError.signedOut(.claude) }
        let expiresAt = number(oauth["expiresAt"]).map { Date(timeIntervalSince1970: $0 / 1000) }
        if let expiresAt, expiresAt <= now { throw AIUsageError.expired(.claude) }
        return Credentials(accessToken: token, plan: plan(oauth["subscriptionType"] as? String), expiresAt: expiresAt)
    }

    public static func request(_ credentials: Credentials) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(betaHeader, forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    /// `{"five_hour": {"utilization": 12.0, "resets_at": "2026-…Z"}, "seven_day": {…}, …}`
    public static func parse(_ data: Data, plan: String?, fetchedAt: Date) throws -> ProviderUsage {
        let json = try object(data, .claude)
        let windows = [("five_hour", "5 hours"), ("seven_day", "Week")].compactMap { key, label -> UsageWindow? in
            guard let window = json[key] as? [String: Any], let used = number(window["utilization"]) else { return nil }
            return UsageWindow(label: label, usedPercent: used, resetsAt: (window["resets_at"] as? String).flatMap(parseDate))
        }
        guard !windows.isEmpty else {
            throw AIUsageError.badResponse(.claude, "no five_hour or seven_day in \(json.keys.sorted().joined(separator: ", "))")
        }
        return ProviderUsage(provider: .claude, plan: plan, windows: windows, fetchedAt: fetchedAt)
    }

    static func parseDate(_ text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }
}

// MARK: - ChatGPT

/// ChatGPT plan limits (the ones Codex counts against). Uses Codex's sign-in in
/// ~/.codex/auth.json. The endpoint isn't a public API; this format was checked against the
/// live server on 2026-12-10.
public enum ChatGPTUsageAPI {
    public static let url = URL(string: "https://chatgpt.com/backend-api/wham/usage")!
    public static var authFile: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/auth.json")
    }

    public struct Credentials: Equatable, Sendable {
        public var accessToken: String
        public var accountID: String?

        public init(accessToken: String, accountID: String?) {
            self.accessToken = accessToken
            self.accountID = accountID
        }
    }

    public static func credentials(fromAuthFile data: Data) throws -> Credentials {
        let json = try object(data, .chatGPT)
        guard let tokens = json["tokens"] as? [String: Any],
              let token = tokens["access_token"] as? String, !token.isEmpty
        else { throw AIUsageError.signedOut(.chatGPT) }
        return Credentials(accessToken: token, accountID: tokens["account_id"] as? String)
    }

    public static func request(_ credentials: Credentials) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        if let account = credentials.accountID {
            request.setValue(account, forHTTPHeaderField: "ChatGPT-Account-Id")
        }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    /// `{"plan_type": "plus", "rate_limit": {"primary_window": {"used_percent": 18,
    /// "limit_window_seconds": 18000, "reset_at": 1796957425}, "secondary_window": {…}}, …}`
    public static func parse(_ data: Data, fetchedAt: Date) throws -> ProviderUsage {
        let json = try object(data, .chatGPT)
        guard let limits = json["rate_limit"] as? [String: Any] else {
            throw AIUsageError.badResponse(.chatGPT, "no rate_limit")
        }
        let windows = ["primary_window", "secondary_window"].compactMap { key -> UsageWindow? in
            guard let window = limits[key] as? [String: Any], let used = number(window["used_percent"]) else { return nil }
            let seconds = number(window["limit_window_seconds"]).map { Int($0) }
            return UsageWindow(
                label: seconds.map(UsageWindow.label(forSeconds:)) ?? "Limit",
                usedPercent: used,
                resetsAt: number(window["reset_at"]).map { Date(timeIntervalSince1970: $0) }
            )
        }
        guard !windows.isEmpty else { throw AIUsageError.badResponse(.chatGPT, "no limit windows") }
        let credits = (json["rate_limit_reset_credits"] as? [String: Any]).flatMap { number($0["available_count"]) }.map { Int($0) }
        return ProviderUsage(
            provider: .chatGPT, plan: plan(json["plan_type"] as? String), windows: windows,
            resetCredits: credits, fetchedAt: fetchedAt
        )
    }
}

extension ProviderUsage {
    /// The window with the least left, if it's under the low threshold.
    public var lowWindow: UsageWindow? {
        windows
            .filter { UsageLevel(leftPercent: $0.leftPercent) == .low }
            .min { $0.leftPercent < $1.leftPercent }
    }
}

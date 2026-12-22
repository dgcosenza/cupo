import Foundation
import CupoCore

/// The Gemini chat Usage page query, and the reading Cupo makes from its answer.
///
/// The query is the one the Gemini web app runs for Settings → Usage. It is separate from Gemini CLI and from
/// Antigravity. This type does no I/O: it builds the address and reads a response that the caller already has.
enum GeminiWebUsage {
    /// The public query signature of UsagePageQuery. It identifies the query document, not the account.
    static let querySignature = "2/5lDNmBrHIZkSoin7wYb4bP/STTnKMgWgTsrorauoKeg="

    /// The variables the Usage page sends. The key order matches the page, so the request is the one Google expects.
    static let variables = #"{"g1Request":{"entrypoints":["GEMINI_USAGE_SETTINGS_UPGRADE_BANNER"]},"workspaceRequest":{"recommendationsForSurfaceRequests":[]},"includeUsageLimits":true}"#

    /// Account path prefixes tried in order. An empty prefix is the default Google account.
    static let accountPrefixes = ["", "/u/1", "/u/2", "/u/3"]

    /// What one HTTP response means for the account loop.
    enum Outcome: Equatable {
        /// A reading with at least one chat window.
        case reading(ProviderReading)
        /// This Google account has no Gemini chat windows. Try the next prefix.
        case nextAccount
        /// The browser session is signed out, or Google sent a login page. Try the next Chrome profile.
        case signedOut
        /// Google asked for a browser check. Retrying another account will not pass it.
        case verification
        case rateLimited(TimeInterval?)
        /// The page answered 5xx.
        case temporarilyUnavailable
        /// The account answered, and neither chat window was in it.
        case noWindows
        case invalid

        /// A fixed label for the log. It has no window text, plan name or response body.
        var logLabel: String {
            switch self {
            case .reading: "reading"
            case .nextAccount: "nextAccount"
            case .signedOut: "signedOut"
            case .verification: "verification"
            case .rateLimited: "rateLimited"
            case .temporarilyUnavailable: "unavailable"
            case .noWindows: "noWindows"
            case .invalid: "invalid"
            }
        }
    }

    /// The Usage page request for one account prefix. The host is always `gemini.google.com`.
    static func url(accountPrefix: String) -> URL? {
        guard accountPrefixes.contains(accountPrefix) else { return nil }
        let path = accountPrefix + "/_/BardChatUi/graphql/schemas/GEMINI_WEB_GRAPHQL/executeQuery"
        var components = URLComponents()
        components.scheme = "https"
        components.host = "gemini.google.com"
        components.path = path
        components.queryItems = [
            URLQueryItem(name: "query_signature", value: Self.querySignature),
            URLQueryItem(name: "variables", value: Self.variables),
        ]
        return components.url
    }

    /// Classifies one response. The body is never copied into an error.
    static func classify(_ response: HTTPResponse, now: Date = Date()) -> Outcome {
        if (300..<400).contains(response.status) {
            let location = response.headers["location"] ?? ""
            if location.contains("google.com/sorry") { return .verification }
            return .signedOut
        }
        if response.status == 401 || response.status == 403 { return .signedOut }
        if response.status == 429 || response.status == 503 {
            if let retryAfter = response.retryAfter(relativeTo: now) {
                return .rateLimited(retryAfter)
            }
            if response.status == 429 {
                return .rateLimited(nil)
            }
            return .temporarilyUnavailable
        }
        if response.status >= 500 { return .temporarilyUnavailable }
        guard response.status == 200 else { return .invalid }
        if response.body.prefix(1) == Data("<".utf8) { return .signedOut }
        return classifyBody(response.body)
    }

    /// The reading inside a 200 body, or why that body is not a reading.
    static func classifyBody(_ body: Data) -> Outcome {
        let payload = stripPrefix(body)
        guard let document = try? JSONValue.parse(payload), let entries = document.arrayValue else {
            return .invalid
        }
        let viewers = entries.compactMap { entry -> JSONValue? in
            guard let data = entry["data"].objectValue, data.keys.contains("viewer") else { return nil }
            return entry
        }
        guard !viewers.isEmpty else { return .invalid }
        let entry = viewers.first { locatedUsage($0["data"]["viewer"]) != nil }
            ?? viewers.first { deniedNullContainer($0) }
            ?? viewers[0]
        let viewer = entry["data"]["viewer"]
        if viewer.isNull { return .signedOut }
        guard let located = locatedUsage(viewer) else {
            return deniedNullContainer(entry) ? .nextAccount : .invalid
        }
        if located.value.isNull {
            return denial(of: entry, path: located.path) ? .nextAccount : .invalid
        }
        guard let pools = located.value["pools"].arrayValue else { return .invalid }
        let reading = reading(from: pools, tier: located.value["subscriptionTier"].stringValue)
        return reading.windows.isEmpty ? .noWindows : .reading(reading)
    }

    // MARK: Pools

    /// One pool Cupo knows how to show.
    private struct PoolShape {
        let type: String
        let window: StandardWindow
    }

    private static let pools: [PoolShape] = [
        PoolShape(type: "GXU_FIVE_HOURLY", window: .fiveHour),
        PoolShape(type: "GXU_WEEKLY", window: .weekly),
    ]

    /// The chat windows in `pools`. A pool Cupo does not know, including overage credit, is skipped.
    private static func reading(from pools: [JSONValue], tier: String?) -> ProviderReading {
        var windows: [QuotaWindow] = []
        for shape in Self.pools {
            guard let pool = pools.first(where: { $0["poolType"].stringValue == shape.type }),
                  let fraction = usedFraction(pool["percentageUsed"]) else {
                continue
            }
            let reset = FlexibleDateParser.date(from: pool["gxu"]["windowRefreshesAt"])
            windows.append(QuotaWindow(
                id: shape.window.id,
                kind: shape.window.kind,
                title: shape.window.title,
                usedFraction: fraction,
                resetsAt: reset,
                duration: shape.window.duration
            ))
        }
        return ProviderReading(windows: windows, planName: planName(tier), source: .liveAPI)
    }

    /// `percentageUsed` is a fraction in `0...1`. A value in `(1, 100]` is accepted as a percentage, because a
    /// changed response must not be shown as a full window. Anything else is not a reading.
    private static func usedFraction(_ value: JSONValue) -> Double? {
        guard let number = value.doubleValue, number >= 0 else { return nil }
        if number <= 1 { return number }
        if number <= 100 { return number / 100 }
        return nil
    }

    /// Maps Gemini subscription tier identifiers to user-facing plan labels.
    private static func planName(_ tier: String?) -> String? {
        switch tier {
        case "TIER1": return "Pro"
        case "TIER2": return "Ultra"
        default: return nil
        }
    }

    // MARK: Document shape

    /// Where `getUsageInfo` sits, and the error path Google uses when that field is null.
    private struct LocatedUsage {
        let value: JSONValue
        let path: [String]
    }

    /// The usage object, whether it is nested under the limits container or on the older `viewer.rpcs` path.
    private static func locatedUsage(_ viewer: JSONValue) -> LocatedUsage? {
        guard let members = viewer.objectValue else { return nil }
        if let limits = members["if_can_see_usage_limits"], let container = limits.objectValue,
           let usage = container["rpcs"]?.objectValue?["getUsageInfo"] {
            return LocatedUsage(
                value: usage,
                path: ["viewer", "if_can_see_usage_limits", "rpcs", "getUsageInfo"]
            )
        }
        if let usage = members["rpcs"]?.objectValue?["getUsageInfo"] {
            return LocatedUsage(value: usage, path: ["viewer", "rpcs", "getUsageInfo"])
        }
        return nil
    }

    /// `true` when the limits container is explicitly null and every error on that path is a permission denial.
    private static func deniedNullContainer(_ entry: JSONValue) -> Bool {
        guard let viewer = entry["data"]["viewer"].objectValue,
              viewer.keys.contains("if_can_see_usage_limits"),
              viewer["if_can_see_usage_limits"]?.isNull == true else {
            return false
        }
        let denied = errors(in: entry).filter { error in
            let path = stringPath(error["path"])
            return path.count >= 2 && path[0] == "viewer" && path[1] == "if_can_see_usage_limits"
        }
        return !denied.isEmpty && denied.allSatisfy(isDenial)
    }

    /// `true` when every error on `path` is a permission denial, and there is at least one.
    private static func denial(of entry: JSONValue, path: [String]) -> Bool {
        let matched = errors(in: entry).filter { stringPath($0["path"]) == path }
        return !matched.isEmpty && matched.allSatisfy(isDenial)
    }

    /// Permission-denied status codes from the Usage page: 7 and 16.
    private static func isDenial(_ error: JSONValue) -> Bool {
        let code = error["extensions"]["status"]["code"].intValue
        return code == 7 || code == 16
    }

    private static func errors(in entry: JSONValue) -> [JSONValue] {
        entry["errors"].arrayValue ?? []
    }

    private static func stringPath(_ value: JSONValue) -> [String] {
        value.arrayValue?.compactMap(\.stringValue) ?? []
    }

    /// Drops the `)]}'` prefix Google puts in front of this response, and the white space around it.
    private static func stripPrefix(_ body: Data) -> Data {
        guard let text = String(data: body, encoding: .utf8) else { return body }
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix(")]}'") {
            trimmed = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return Data(trimmed.utf8)
    }
}

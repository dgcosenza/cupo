import Foundation
import CupoCore

/// Normalizes Meta Muse Code subscription tier strings into Cupo display plan names.
enum MuseCodeTier {
    /// Supported plan display names offered for Meta Muse Code.
    static let knownPlans = ["Everyday", "High", "Power", "Maximum", "Contributor", "Free"]

    /// Normalizes a raw API tier (`everyday_usage`, `high_usage`, `power_usage`, `maximum_usage`,
    /// `contributor`, `free`, etc.) or user-entered plan name.
    static func normalize(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        let lower = trimmed.lowercased()
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")
        switch lower {
        case "everyday_usage", "everyday":
            return "Everyday"
        case "high_usage", "high":
            return "High"
        case "power_usage", "power":
            return "Power"
        case "maximum_usage", "maximum", "max_usage", "max":
            return "Maximum"
        case "contributor", "contributor_usage", "oss_contributor":
            return "Contributor"
        case "free", "free_usage", "free_tier":
            return "Free"
        default:
            let base = lower.hasSuffix("_usage") ? String(lower.dropLast(6)) : lower
            let words = base.split(separator: "_").map { part -> String in
                guard let first = part.first else { return "" }
                return first.uppercased() + part.dropFirst()
            }
            let joined = words.joined(separator: " ")
            return joined.isEmpty ? trimmed : joined
        }
    }
}

/// Live HTTP client and payload mapper for `POST https://api.meta.ai/muse-code/key`.
enum MuseCodeAPI {
    static let endpointURLString = "https://api.meta.ai/muse-code/key"
    static let defaultWindowSeconds: TimeInterval = 18_000
    static let defaultWeeklySeconds: TimeInterval = 7 * 86_400

    /// Sends `POST https://api.meta.ai/muse-code/key` with `Authorization: Bearer <token>` and parses the quota response.
    static func fetch(
        credential: MuseCodeCredential,
        account: AgentAccount,
        in environment: ProviderEnvironment
    ) async throws -> ProviderReading {
        guard let url = URL(string: endpointURLString) else {
            throw ProviderError.invalidResponse(MuseCodeMessages.unreadableResponse)
        }
        let request = HTTPRequest(
            method: "POST",
            url: url,
            headers: [
                "Authorization": "Bearer \(credential.token)",
                "Content-Type": "application/json",
                "Accept": "application/json",
                "User-Agent": environment.userAgent,
            ],
            body: Data("{}".utf8),
            timeout: 20
        )

        let response: HTTPResponse
        do {
            response = try await environment.http.send(request)
        } catch let error as ProviderError {
            throw error
        } catch let error as CancellationError {
            throw error
        } catch {
            throw ProviderError.network(MuseCodeMessages.connectionFailed)
        }

        let now = environment.now()
        switch response.status {
        case 200...299:
            let root: JSONValue
            do {
                root = try JSONValue.parse(response.body)
            } catch {
                throw ProviderError.invalidResponse(MuseCodeMessages.unreadableResponse)
            }
            return try mapReading(
                from: root,
                credential: credential,
                configuredPlan: account.setting(ProviderSettingKey.planName),
                now: now,
                source: .liveAPI
            )
        case 401, 403:
            if credential.isInferenceAPIKey {
                throw ProviderError.needsAuthentication(MuseCodeMessages.llmKeyGuidance)
            }
            throw ProviderError.needsAuthentication(MuseCodeMessages.sessionExpired)
        case 429:
            throw ProviderError.rateLimited(retryAfter: response.retryAfter(relativeTo: now))
        case 500...599:
            throw ProviderError.network(MuseCodeMessages.temporarilyUnavailable)
        default:
            throw ProviderError.invalidResponse(MuseCodeMessages.unexpectedStatus(response.status))
        }
    }

    /// Maps a parsed JSON payload from `POST https://api.meta.ai/muse-code/key` (or `muse usage` JSON) into a `ProviderReading`.
    static func mapReading(
        from root: JSONValue,
        credential: MuseCodeCredential? = nil,
        configuredPlan: String? = nil,
        now: Date,
        source: SnapshotSource
    ) throws -> ProviderReading {
        guard root.objectValue != nil else {
            throw ProviderError.invalidResponse(MuseCodeMessages.unreadableResponse)
        }

        let authStatus = (root["auth_status"].nonBlankText ?? root["authStatus"].nonBlankText)?.lowercased()
        if let authStatus, ["unauthenticated", "expired", "invalid", "revoked"].contains(authStatus) {
            if credential?.isInferenceAPIKey == true {
                throw ProviderError.needsAuthentication(MuseCodeMessages.llmKeyGuidance)
            }
            throw ProviderError.needsAuthentication(MuseCodeMessages.sessionExpired)
        }

        let rawTier = root["tier"].nonBlankText
            ?? root["plan"].nonBlankText
            ?? root["subscription_tier"].nonBlankText
            ?? root["data"]["tier"].nonBlankText
            ?? root["subscription"]["tier"].nonBlankText
        let planName = MuseCodeTier.normalize(rawTier)
            ?? MuseCodeTier.normalize(credential?.planHint)
            ?? MuseCodeTier.normalize(configuredPlan)

        let accountLabel = root["email"].nonBlankText
            ?? root["user_email"].nonBlankText
            ?? root["account_email"].nonBlankText
            ?? root["user"]["email"].nonBlankText
            ?? credential?.accountLabel

        let subsUsage = firstNonNull(root["subs_usage"], root["data"]["subs_usage"], root["usage"]["subs_usage"])
        var windows: [QuotaWindow] = []
        var facts: [UsageFact] = []

        if let subsObj = subsUsage.objectValue, !subsObj.isEmpty {
            // Check nested five_hour / session object first, then flat fields on subs_usage.
            let primaryObj = firstNonNull(
                subsUsage["five_hour"],
                subsUsage["fiveHour"],
                subsUsage["session"],
                subsUsage["short_term"],
                subsUsage
            )
            if let primary = parseWindow(
                from: primaryObj,
                defaultID: StandardWindow.fiveHour.id,
                defaultKind: .fiveHour,
                defaultTitle: StandardWindow.fiveHour.title,
                defaultDuration: defaultWindowSeconds,
                now: now
            ) {
                windows.append(primary)
            }

            if let remaining = subsUsage["requests_remaining"].intValue ?? subsUsage["requestsRemaining"].intValue,
               remaining >= 0 {
                let value: String
                if let limit = subsUsage["requests_limit"].intValue ?? subsUsage["requestsLimit"].intValue, limit > 0 {
                    value = "\(remaining) of \(limit)"
                } else {
                    value = "\(remaining)"
                }
                facts.append(UsageFact(label: MuseCodeMessages.requestsRemainingLabel, value: value))
            }

            // Optional weekly window inside subs_usage or at top level.
            let weeklyCandidate = firstNonNull(
                subsUsage["weekly"],
                subsUsage["seven_day"],
                subsUsage["sevenDay"],
                subsUsage["weekly_usage"],
                root["weekly_usage"],
                root["weekly"]
            )
            if let weekly = parseWindow(
                from: weeklyCandidate,
                defaultID: StandardWindow.weekly.id,
                defaultKind: .weekly,
                defaultTitle: StandardWindow.weekly.title,
                defaultDuration: defaultWeeklySeconds,
                now: now
            ) {
                windows.append(weekly)
            } else if let flatWeekly = parseFlatWeeklyWindow(from: subsUsage, now: now) {
                windows.append(flatWeekly)
            }
        } else {
            // Also support CLI JSON shape with top-level five_hour / weekly or windows array.
            if let primary = parseWindow(
                from: firstNonNull(root["five_hour"], root["fiveHour"]),
                defaultID: StandardWindow.fiveHour.id,
                defaultKind: .fiveHour,
                defaultTitle: StandardWindow.fiveHour.title,
                defaultDuration: defaultWindowSeconds,
                now: now
            ) {
                windows.append(primary)
            }
            if let weekly = parseWindow(
                from: firstNonNull(root["weekly"], root["seven_day"], root["weekly_usage"]),
                defaultID: StandardWindow.weekly.id,
                defaultKind: .weekly,
                defaultTitle: StandardWindow.weekly.title,
                defaultDuration: defaultWeeklySeconds,
                now: now
            ) {
                windows.append(weekly)
            }
            if windows.isEmpty, let list = root["windows"].arrayValue {
                for entry in list {
                    let kindHint = (entry["kind"].nonBlankText ?? entry["id"].nonBlankText ?? "").lowercased()
                    let isWeekly = kindHint.contains("week") || kindHint.contains("7d") || kindHint.contains("seven")
                    if let parsed = parseWindow(
                        from: entry,
                        defaultID: isWeekly ? StandardWindow.weekly.id : StandardWindow.fiveHour.id,
                        defaultKind: isWeekly ? .weekly : .fiveHour,
                        defaultTitle: isWeekly ? StandardWindow.weekly.title : StandardWindow.fiveHour.title,
                        defaultDuration: isWeekly ? defaultWeeklySeconds : defaultWindowSeconds,
                        now: now
                    ) {
                        windows.append(parsed)
                    }
                }
            }
            if windows.isEmpty,
               let direct = parseWindow(
                   from: root,
                   defaultID: StandardWindow.fiveHour.id,
                   defaultKind: .fiveHour,
                   defaultTitle: StandardWindow.fiveHour.title,
                   defaultDuration: defaultWindowSeconds,
                   now: now
               ) {
                windows.append(direct)
            }
            if let remaining = root["requests_remaining"].intValue ?? root["requestsRemaining"].intValue,
               remaining >= 0 {
                facts.append(UsageFact(label: MuseCodeMessages.requestsRemainingLabel, value: "\(remaining)"))
            }
        }

        // Idle window handling: authenticated (or valid tier) with subs_usage omitted/null/empty returns a clean 0% 5h window.
        if windows.isEmpty {
            let isAuthenticated = authStatus == "authenticated" || authStatus == "ok" || authStatus == "active"
            let hasSubsUsageKey = root.objectValue?.keys.contains("subs_usage") == true
            let hasIdleSubsUsage = hasSubsUsageKey && (root["subs_usage"].isNull || root["subs_usage"].objectValue?.isEmpty == true)
            let hasValidIdentity = isAuthenticated || rawTier != nil || hasIdleSubsUsage
            guard hasValidIdentity else {
                throw ProviderError.invalidResponse(MuseCodeMessages.unreadableResponse)
            }
            windows.append(QuotaWindow(
                id: StandardWindow.fiveHour.id,
                kind: .fiveHour,
                title: StandardWindow.fiveHour.title,
                usedFraction: 0,
                resetsAt: nil,
                duration: defaultWindowSeconds,
                note: MuseCodeMessages.idleWindowNote
            ))
        }

        return ProviderReading(
            windows: windows,
            planName: planName,
            accountLabel: accountLabel,
            facts: facts,
            source: source,
            dataAsOf: nil
        )
    }

    private static func parseWindow(
        from value: JSONValue,
        defaultID: String,
        defaultKind: WindowKind,
        defaultTitle: String,
        defaultDuration: TimeInterval,
        now: Date
    ) -> QuotaWindow? {
        guard value.objectValue != nil else { return nil }
        guard let usedFraction = extractUsedFraction(from: value) else { return nil }

        let rawDuration = value["window_seconds"].doubleValue
            ?? value["windowSeconds"].doubleValue
            ?? value["duration_seconds"].doubleValue
            ?? value["durationSeconds"].doubleValue
        let duration: TimeInterval
        if let rawDuration, rawDuration.isFinite, rawDuration > 0 {
            duration = rawDuration
        } else {
            duration = defaultDuration
        }

        let (kind, id, title) = resolveWindowIdentity(
            duration: duration,
            defaultID: defaultID,
            defaultKind: defaultKind,
            defaultTitle: defaultTitle
        )
        let resetsAt = extractResetDate(from: value, now: now)
        let note = value["note"].nonBlankText

        return QuotaWindow(
            id: id,
            kind: kind,
            title: title,
            usedFraction: usedFraction,
            resetsAt: resetsAt,
            duration: duration,
            note: note
        )
    }

    private static func parseFlatWeeklyWindow(from subs: JSONValue, now: Date) -> QuotaWindow? {
        let usedFraction: Double?
        if let pct = subs["weekly_used_percent"].doubleValue ?? subs["weeklyUsedPercent"].doubleValue {
            usedFraction = QuotaWindow.clamp(pct / 100.0)
        } else if let used = subs["weekly_used"].doubleValue, let limit = subs["weekly_limit"].doubleValue, limit > 0 {
            usedFraction = QuotaWindow.clamp(used / limit)
        } else {
            usedFraction = nil
        }
        guard let usedFraction else { return nil }

        let rawDuration = subs["weekly_window_seconds"].doubleValue
        let duration: TimeInterval
        if let rawDuration, rawDuration.isFinite, rawDuration > 0 {
            duration = rawDuration
        } else {
            duration = defaultWeeklySeconds
        }
        let resetsAt: Date?
        if let direct = FlexibleDateParser.date(from: firstNonNull(subs["weekly_reset_at"], subs["weekly_resets_at"], subs["weeklyResetAt"])) {
            resetsAt = direct
        } else if let seconds = subs["weekly_reset_in_seconds"].doubleValue ?? subs["weeklyResetInSeconds"].doubleValue,
                  seconds.isFinite, seconds >= 0, seconds <= Self.maxResetSeconds {
            resetsAt = now.addingTimeInterval(seconds)
        } else {
            resetsAt = nil
        }

        return QuotaWindow(
            id: StandardWindow.weekly.id,
            kind: .weekly,
            title: StandardWindow.weekly.title,
            usedFraction: usedFraction,
            resetsAt: resetsAt,
            duration: duration
        )
    }

    private static func extractUsedFraction(from value: JSONValue) -> Double? {
        if let pct = value["used_percent"].doubleValue
            ?? value["usedPercent"].doubleValue
            ?? value["percent_used"].doubleValue
            ?? value["utilization"].doubleValue {
            return QuotaWindow.clamp(pct / 100.0)
        }
        if let fraction = value["used_fraction"].doubleValue ?? value["usedFraction"].doubleValue {
            return QuotaWindow.clamp(fraction)
        }
        if let remainingPct = value["remaining_percent"].doubleValue ?? value["remainingPercent"].doubleValue {
            return QuotaWindow.clamp((100.0 - remainingPct) / 100.0)
        }
        if let used = value["used"].doubleValue, let limit = value["limit"].doubleValue, limit > 0 {
            return QuotaWindow.clamp(used / limit)
        }
        return nil
    }

    /// Upper bound on relative reset offsets (10 years) so absurd payloads never produce distant-future dates.
    private static let maxResetSeconds: TimeInterval = 10 * 365 * 86_400

    private static func extractResetDate(from value: JSONValue, now: Date) -> Date? {
        let dateField = firstNonNull(
            value["reset_at"],
            value["resets_at"],
            value["resetAt"],
            value["resetsAt"]
        )
        if let parsed = FlexibleDateParser.date(from: dateField) {
            return parsed
        }
        if let seconds = value["reset_in_seconds"].doubleValue
            ?? value["resetInSeconds"].doubleValue
            ?? value["resets_in_seconds"].doubleValue,
           seconds.isFinite, seconds >= 0, seconds <= Self.maxResetSeconds {
            return now.addingTimeInterval(seconds)
        }
        return nil
    }

    private static func resolveWindowIdentity(
        duration: TimeInterval,
        defaultID: String,
        defaultKind: WindowKind,
        defaultTitle: String
    ) -> (WindowKind, String, String) {
        if defaultKind == .weekly || abs(duration - defaultWeeklySeconds) <= 3_600 {
            return (.weekly, StandardWindow.weekly.id, StandardWindow.weekly.title)
        }
        if abs(duration - defaultWindowSeconds) <= 900 || defaultKind == .fiveHour {
            return (.fiveHour, StandardWindow.fiveHour.id, StandardWindow.fiveHour.title)
        }
        if abs(duration - 86_400) <= 900 {
            return (.daily, "daily", "Daily")
        }
        return (defaultKind, defaultID, defaultTitle)
    }

    private static func firstNonNull(_ values: JSONValue...) -> JSONValue {
        for value in values where !value.isNull {
            return value
        }
        return .null
    }
}

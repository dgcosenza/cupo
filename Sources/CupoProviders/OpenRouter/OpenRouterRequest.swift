import Foundation
import CupoCore

/// The two requests of the standalone OpenRouter provider: the key's allowance and the account's credit.
enum OpenRouterRequest {
    /// The key endpoint.
    static let keyURL = URL(string: "https://openrouter.ai/api/v1/key")!
    /// The credits endpoint.
    static let creditsURL = URL(string: "https://openrouter.ai/api/v1/credits")!

    /// A GET request with the key as its bearer token.
    static func request(for url: URL, key: String, userAgent: String) -> HTTPRequest {
        HTTPRequest(method: "GET", url: url, headers: [
            "Authorization": "Bearer \(key)",
            "Accept": "application/json",
            "User-Agent": userAgent,
        ])
    }

    /// Sends the key request. A transport failure becomes unreachable; a cancelled task is rethrown.
    static func sendKey(key: String, in environment: ProviderEnvironment) async throws -> HTTPResponse {
        do {
            return try await environment.http.send(request(for: keyURL, key: key, userAgent: environment.userAgent))
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as ProviderError {
            throw error
        } catch {
            throw ProviderError.network(OpenRouterMessage.temporarilyUnavailable)
        }
    }

    /// Sends the credits request. A failure returns nil, so a missing credit never fails the reading.
    static func sendCredits(key: String, in environment: ProviderEnvironment) async throws -> HTTPResponse? {
        do {
            return try await environment.http.send(request(for: creditsURL, key: key, userAgent: environment.userAgent))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return nil
        }
    }

    /// Maps a key response to a reading, using the credits response when it is available.
    static func reading(keyResponse: HTTPResponse, creditsResponse: HTTPResponse?) throws -> ProviderReading {
        switch keyResponse.status {
        case 200:
            break
        case 401:
            throw ProviderError.needsAuthentication(OpenRouterMessage.rejected)
        case 403:
            throw ProviderError.unavailable(OpenRouterMessage.noAccess)
        case 429:
            throw ProviderError.rateLimited(retryAfter: keyResponse.retryAfter)
        case 500...599:
            throw ProviderError.network(OpenRouterMessage.temporarilyUnavailable)
        default:
            throw ProviderError.invalidResponse(OpenRouterMessage.unexpectedStatus(keyResponse.status))
        }
        let parsed: JSONValue
        do {
            parsed = try JSONValue.parse(keyResponse.body)
        } catch {
            throw ProviderError.invalidResponse(OpenRouterMessage.unreadable)
        }
        guard parsed["data"].objectValue != nil else {
            throw ProviderError.invalidResponse(OpenRouterMessage.unreadable)
        }
        let dataValue = parsed["data"]

        var windows: [QuotaWindow] = []
        if let limit = dataValue["limit"].doubleValue, limit > 0, limit.isFinite {
            let remaining = dataValue["limit_remaining"].doubleValue
            let usage = dataValue["usage"].doubleValue
            let usedFraction: Double
            if let remaining {
                usedFraction = QuotaWindow.clamp(1 - remaining / limit)
            } else if let usage {
                usedFraction = QuotaWindow.clamp(usage / limit)
            } else {
                usedFraction = 0
            }
            let (kind, duration): (WindowKind, TimeInterval)
            switch dataValue["limit_reset"].stringValue?.lowercased() {
            case "daily":
                (kind, duration) = (.daily, 86400)
            case "weekly":
                (kind, duration) = (.weekly, 604800)
            case "monthly", nil:
                (kind, duration) = (.monthly, 2592000)
            default:
                (kind, duration) = (.monthly, 2592000)
            }
            let note: String?
            if let remaining {
                let safeRemaining = remaining.isFinite ? remaining : 0
                let clampedRemaining = min(limit, max(0, safeRemaining))
                note = String(localized: "\(OpenRouterFormat.compact(clampedRemaining)) of \(OpenRouterFormat.compact(limit)) USD left")
            } else {
                note = nil
            }
            windows.append(QuotaWindow(
                id: "key-limit",
                kind: kind,
                title: String(localized: "Key limit"),
                usedFraction: usedFraction,
                resetsAt: nil,
                duration: duration,
                note: note
            ))
        }

        var facts: [UsageFact] = []
        if let usageMonthly = dataValue["usage_monthly"].doubleValue {
            facts.append(UsageFact(label: String(localized: "Used this month (UTC)"), value: OpenRouterFormat.dollars(usageMonthly)))
        }
        if let usage = dataValue["usage"].doubleValue {
            facts.append(UsageFact(label: String(localized: "Used in total"), value: OpenRouterFormat.dollars(usage)))
        }
        if let reset = dataValue["limit_reset"].nonBlankText {
            facts.append(UsageFact(label: String(localized: "Limit reset"), value: reset.prefix(1).uppercased() + reset.dropFirst().lowercased()))
        }
        // Credit balance from the credits endpoint.
        if let creditsResponse, creditsResponse.status == 200,
           let credits = OpenRouterCredits(body: creditsResponse.body) {
            let value = OpenRouterFormat.dollars(credits.remainingUSD)
            facts.append(UsageFact(label: String(localized: "Balance"), value: value))
        }

        let planName: String? = nil

        return ProviderReading(
            windows: windows,
            planName: planName,
            accountLabel: dataValue["label"].nonBlankText,
            facts: facts,
            source: .liveAPI
        )
    }
}

/// Number formatting for OpenRouter facts.
enum OpenRouterFormat {
    static func dollars(_ amount: Double) -> String {
        let value = amount.isFinite ? max(0, amount) : 0
        return "$" + String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    static func compact(_ amount: Double) -> String {
        let value = amount.isFinite ? amount : 0
        if value == value.rounded() && abs(value) < 1e15 {
            return String(Int(value))
        }
        return String(value)
    }
}

import Foundation
import CupoCore

/// The single request of the DeepSeek provider.
enum DeepSeekRequest {
    static let endpoint = URL(string: "https://api.deepseek.com/user/balance")!

    static func request(key: String, userAgent: String) -> HTTPRequest {
        HTTPRequest(method: "GET", url: endpoint, headers: [
            "Authorization": "Bearer \(key)",
            "Accept": "application/json",
            "User-Agent": userAgent,
        ])
    }

    static func send(key: String, in environment: ProviderEnvironment) async throws -> HTTPResponse {
        do {
            return try await environment.http.send(request(key: key, userAgent: environment.userAgent))
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as ProviderError {
            throw error
        } catch {
            throw ProviderError.network(DeepSeekMessage.temporarilyUnavailable)
        }
    }

    static func reading(for response: HTTPResponse) throws -> ProviderReading {
        switch response.status {
        case 200:
            break
        case 401:
            throw ProviderError.needsAuthentication(DeepSeekMessage.rejected)
        case 403:
            throw ProviderError.unavailable(DeepSeekMessage.unavailableBalance)
        case 429:
            throw ProviderError.rateLimited(retryAfter: response.retryAfter)
        case 500...599:
            throw ProviderError.network(DeepSeekMessage.temporarilyUnavailable)
        default:
            throw ProviderError.invalidResponse(DeepSeekMessage.unexpectedStatus(response.status))
        }

        let parsed: JSONValue
        do {
            parsed = try JSONValue.parse(response.body)
        } catch {
            throw ProviderError.invalidResponse(DeepSeekMessage.unreadable)
        }
        guard parsed["balance_infos"].arrayValue != nil else {
            throw ProviderError.invalidResponse(DeepSeekMessage.unreadable)
        }
        let isAvailable = parsed["is_available"].boolValue
        if isAvailable == false {
            throw ProviderError.unavailable(DeepSeekMessage.unavailableBalance)
        }

        let infos = parsed["balance_infos"].arrayValue ?? []
        var facts: [UsageFact] = []
        for info in infos {
            guard let currency = info["currency"].nonBlankText else { continue }
            let total = info["total_balance"].doubleValue
            let topped = info["topped_up_balance"].doubleValue
            let granted = info["granted_balance"].doubleValue

            if let total {
                facts.append(UsageFact(label: String(localized: "Balance"), value: DeepSeekFormat.money(total, currency: currency)))
            }
            if let topped {
                facts.append(UsageFact(label: String(localized: "Topped up"), value: DeepSeekFormat.money(topped, currency: currency)))
            }
            if let granted {
                facts.append(UsageFact(label: String(localized: "Granted, not expired"), value: DeepSeekFormat.money(granted, currency: currency)))
            }
        }

        if facts.isEmpty {
            facts.append(UsageFact(label: String(localized: "Balance"), value: String(localized: "No balance reported")))
        }

        return ProviderReading(
            windows: [],
            planName: nil,
            accountLabel: nil,
            facts: facts,
            source: .liveAPI
        )
    }
}

enum DeepSeekFormat {
    static func symbol(for currency: String) -> String {
        switch currency.uppercased() {
        case "USD": return "$"
        case "CNY": return "¥"
        case "EUR": return "€"
        case "GBP": return "£"
        case "JPY": return "¥"
        default: return currency.uppercased() + " "
        }
    }

    static func money(_ amount: Double, currency: String) -> String {
        let value = amount.isFinite ? amount : 0
        let symbol = symbol(for: currency)
        return symbol + String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

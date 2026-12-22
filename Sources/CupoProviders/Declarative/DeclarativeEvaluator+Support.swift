import Foundation
import CupoCore

extension DeclarativeEvaluator {
    static func mapStatus(_ response: HTTPResponse, okStatuses: Set<Int>, now: Date) throws {
        if okStatuses.contains(response.status) { return }
        switch response.status {
        case 401, 403:
            throw ProviderError.needsAuthentication("Check the API key.")
        case 429:
            throw ProviderError.rateLimited(retryAfter: response.retryAfter(relativeTo: now))
        case 300...399:
            throw ProviderError.invalidResponse("The provider sent a redirect that Cupo does not follow.")
        case 500...599:
            throw ProviderError.network(NetworkMessages.connectionFailed)
        default:
            throw ProviderError.unavailable("The provider has no usage available for this account.")
        }
    }

    static func resolveURL(
        _ template: String,
        secret: String,
        settings: [String: String],
        captures: [String: JSONValue],
        selfHosted: Bool,
        now: Date
    ) throws -> URL {
        let resolved: String
        if selfHosted {
            resolved = try resolveSelfHostedURL(
                template, secret: secret, settings: settings, captures: captures, now: now
            )
        } else {
            resolved = resolveTemplate(
                template, secret: secret, settings: settings, captures: captures, now: now, percentEncode: true
            )
        }

        guard let components = URLComponents(string: resolved),
              let scheme = components.scheme?.lowercased(),
              let host = components.host, !host.isEmpty else {
            throw ProviderError.invalidResponse("The declarative provider definition is invalid or uses unsupported syntax.")
        }

        guard scheme == "https" else {
            throw ProviderError.invalidResponse("The declarative provider definition is invalid or uses unsupported syntax.")
        }

        if !selfHosted {
            guard let templateHost = templateLiteralHost(template),
                  host.lowercased() == templateHost.lowercased() else {
                throw ProviderError.invalidResponse("The declarative provider definition is invalid or uses unsupported syntax.")
            }
        }

        guard let url = components.url else {
            throw ProviderError.invalidResponse("The declarative provider definition is invalid or uses unsupported syntax.")
        }
        return url
    }

    private static func resolveSelfHostedURL(
        _ template: String,
        secret: String,
        settings: [String: String],
        captures: [String: JSONValue],
        now: Date
    ) throws -> String {
        let prefix = "{{setting:baseURL}}"
        guard template.hasPrefix(prefix) else {
            throw ProviderError.invalidResponse("The declarative provider definition is invalid or uses unsupported syntax.")
        }
        let rawBaseURL = settings["baseURL"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !rawBaseURL.isEmpty,
              let baseComponents = URLComponents(string: rawBaseURL),
              let scheme = baseComponents.scheme?.lowercased(),
              scheme == "https",
              let host = baseComponents.host, !host.isEmpty,
              baseComponents.user == nil,
              baseComponents.password == nil,
              baseComponents.query == nil,
              baseComponents.fragment == nil else {
            throw ProviderError.invalidResponse("The declarative provider definition is invalid or uses unsupported syntax.")
        }

        let baseString = baseComponents.string ?? rawBaseURL
        let normalizedBase = baseString.hasSuffix("/") ? String(baseString.dropLast()) : baseString
        let remainder = String(template.dropFirst(prefix.count))
        let resolvedRemainder = resolveTemplate(
            remainder, secret: secret, settings: settings, captures: captures, now: now, percentEncode: true
        )
        return normalizedBase + resolvedRemainder
    }

    private static func templateLiteralHost(_ template: String) -> String? {
        if let components = URLComponents(string: template), let host = components.host {
            return host
        }
        guard let schemeRange = template.range(of: "://") else { return nil }
        let afterScheme = template[schemeRange.upperBound...]
        let authorityEnd = afterScheme.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? afterScheme.endIndex
        var authority = String(afterScheme[..<authorityEnd])
        if let at = authority.lastIndex(of: "@") {
            authority = String(authority[authority.index(after: at)...])
        }
        if authority.hasPrefix("["),
           let closeBracket = authority.firstIndex(of: "]") {
            return String(authority[authority.index(after: authority.startIndex)..<closeBracket])
        }
        if let colon = authority.lastIndex(of: ":"), !authority.contains("]") {
            authority = String(authority[..<colon])
        }
        return authority.isEmpty ? nil : authority
    }

    static func resolveTemplate(
        _ template: String,
        secret: String,
        settings: [String: String],
        captures: [String: JSONValue],
        now: Date,
        percentEncode: Bool
    ) -> String {
        var result = ""
        var remainder = template[...]
        while let open = remainder.range(of: "{{") {
            result += String(remainder[..<open.lowerBound])
            let afterOpen = remainder[open.upperBound...]
            guard let close = afterOpen.range(of: "}}") else {
                result += String(remainder[open.lowerBound...])
                return result
            }
            let token = String(afterOpen[..<close.lowerBound])
            let replacement = resolveToken(token, secret: secret, settings: settings, captures: captures, now: now)
            // Settings and captures are caller-supplied and are percent-encoded in a URL. Time tokens are
            // produced by Cupo in a fixed alphabet (`2026-10-01T00:00:00Z`) and the conformance fixtures
            // require those characters to stay literal in the query string.
            let encode = percentEncode && (token.hasPrefix("setting:") || token.hasPrefix("capture:"))
            result += encode ? percentEncodeValue(replacement) : replacement
            remainder = afterOpen[close.upperBound...]
        }
        result += String(remainder)
        return result
    }

    private static func resolveToken(
        _ token: String,
        secret: String,
        settings: [String: String],
        captures: [String: JSONValue],
        now: Date
    ) -> String {
        if token == "secret" { return secret }
        if token.hasPrefix("setting:") {
            let key = String(token.dropFirst("setting:".count))
            return settings[key] ?? ""
        }
        if token.hasPrefix("capture:") {
            let name = String(token.dropFirst("capture:".count))
            return captures[name].flatMap(textForValue) ?? ""
        }
        if token.hasPrefix("time:") {
            return resolveTimeToken(String(token.dropFirst("time:".count)), now: now) ?? ""
        }
        return ""
    }

    private static func resolveTimeToken(_ token: String, now: Date) -> String? {
        guard let separator = token.lastIndex(of: ":") else { return nil }
        let anchor = String(token[..<separator])
        let format = String(token[token.index(after: separator)...])
        let date: Date
        switch anchor {
        case "now":
            date = now
        case "startOfDayUTC":
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
            date = calendar.startOfDay(for: now)
        case "startOfMonthUTC":
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
            let comps = calendar.dateComponents([.year, .month], from: now)
            date = calendar.date(from: comps) ?? now
        default:
            if anchor.hasPrefix("daysAgo("), anchor.hasSuffix(")") {
                let inner = String(anchor.dropFirst("daysAgo(".count).dropLast())
                guard let days = Int(inner), (1...366).contains(days) else { return nil }
                date = now.addingTimeInterval(-Double(days) * 86_400)
            } else {
                return nil
            }
        }

        switch format {
        case "epochSeconds":
            guard let seconds = Int64(exactly: date.timeIntervalSince1970.rounded(.towardZero)) else { return nil }
            return String(seconds)
        case "epochMilliseconds":
            guard let milliseconds = Int64(exactly: (date.timeIntervalSince1970 * 1000).rounded(.towardZero)) else { return nil }
            return String(milliseconds)
        case "rfc3339":
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            return formatter.string(from: date)
        case "date":
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter.string(from: date)
        default:
            return nil
        }
    }

    static func resolveJSON(
        _ value: JSONValue,
        secret: String,
        settings: [String: String],
        captures: [String: JSONValue],
        now: Date
    ) -> JSONValue {
        switch value {
        case .string(let string):
            return .string(resolveTemplate(string, secret: secret, settings: settings, captures: captures, now: now, percentEncode: false))
        case .array(let values):
            return .array(values.map { resolveJSON($0, secret: secret, settings: settings, captures: captures, now: now) })
        case .object(let members):
            return .object(members.mapValues { resolveJSON($0, secret: secret, settings: settings, captures: captures, now: now) })
        default:
            return value
        }
    }

    static func jsonObject(_ value: JSONValue) -> Any {
        switch value {
        case .null: return NSNull()
        case .bool(let b): return b
        case .number(let n): return n
        case .string(let s): return s
        case .array(let a): return a.map(jsonObject)
        case .object(let o): return o.mapValues(jsonObject)
        }
    }

    static func textForValue(_ value: JSONValue) -> String? {
        switch value {
        case .string(let s): return s
        case .number(let n) where n.isFinite:
            if n == n.rounded(.towardZero), abs(n) < 1e15 { return String(Int64(n)) }
            return String(n)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    static func percentEncodeValue(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

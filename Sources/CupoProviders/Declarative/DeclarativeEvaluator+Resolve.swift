import Foundation
import CupoCore

extension DeclarativeEvaluator {
    static func resolvePlan(
        _ plan: DeclarativeDefinition.Plan?,
        responses: [String: JSONValue],
        settings: [String: String]
    ) -> String? {
        guard let plan else { return nil }
        let requestID = plan.from ?? responses.keys.sorted().first
        guard let requestID, let root = responses[requestID],
              let value = value(at: plan.path, in: root, settings: settings),
              let text = textForValue(value), !text.isEmpty else {
            return nil
        }
        return plan.style == "capitalized" ? capitalizeFirst(text) : text
    }

    static func resolveFact(
        _ fact: DeclarativeDefinition.Fact,
        responses: [String: JSONValue],
        settings: [String: String],
        defaultRequestID: String?
    ) -> UsageFact? {
        guard var numberOrText = resolveFactValue(fact.value, responses: responses, settings: settings, defaultRequestID: defaultRequestID) else {
            return nil
        }
        if let minus = fact.minus,
           let minusValue = numericValue(minus, responses: responses, settings: settings, defaultRequestID: defaultRequestID),
           case .number(let number) = numberOrText {
            numberOrText = .number(number - minusValue)
        }

        let rendered: String?
        switch fact.style {
        case "text":
            rendered = renderText(numberOrText)
        case "capitalized":
            rendered = renderText(numberOrText).map(capitalizeFirst)
        case "number":
            rendered = renderNumber(numberOrText)
        case "compact":
            rendered = renderCompact(numberOrText)
        case "currency":
            let currency = resolveCurrency(fact.currency, responses: responses, settings: settings, defaultRequestID: defaultRequestID)
            rendered = renderCurrency(numberOrText, currency: currency)
        case "percent":
            rendered = renderPercent(numberOrText)
        case "yesNo":
            rendered = renderYesNo(numberOrText)
        default:
            rendered = nil
        }
        guard let rendered else { return nil }
        return UsageFact(label: fact.label, value: rendered)
    }

    enum FactValue {
        case number(Double)
        case text(String)
        case bool(Bool)
    }

    private static func resolveFactValue(
        _ source: DeclarativeDefinition.ValueSource,
        responses: [String: JSONValue],
        settings: [String: String],
        defaultRequestID: String?
    ) -> FactValue? {
        guard let raw = responseValue(source, responses: responses, settings: settings, defaultRequestID: defaultRequestID) else {
            return nil
        }
        if case .bool(let b) = raw { return .bool(b) }
        if let number = extractNumber(raw, source: source), number.isFinite { return .number(number) }
        if let text = raw.stringValue { return .text(text) }
        return nil
    }

    private static func resolveCurrency(
        _ source: DeclarativeDefinition.ValueSource?,
        responses: [String: JSONValue],
        settings: [String: String],
        defaultRequestID: String?
    ) -> String? {
        guard let source else { return nil }
        if case .literal(let value) = source.origin, let text = value.stringValue { return text }
        guard let raw = responseValue(source, responses: responses, settings: settings, defaultRequestID: defaultRequestID) else {
            return nil
        }
        return raw.stringValue
    }

    static func resolveWindow(
        _ window: DeclarativeDefinition.Window,
        responses: [String: JSONValue],
        settings: [String: String],
        now: Date,
        defaultRequestID: String?
    ) -> QuotaWindow? {
        guard let usage = resolveUsedFraction(window, responses: responses, settings: settings, defaultRequestID: defaultRequestID) else {
            return nil
        }

        let kind = resolveWindowKind(window, responses: responses, settings: settings, defaultRequestID: defaultRequestID)
        let resetsAt = resolveReset(window.resetsAt, responses: responses, settings: settings, now: now, defaultRequestID: defaultRequestID)
        let duration = resolveDuration(window: window, kind: kind, resetsAt: resetsAt, now: now)
        let note = resolveNote(window.note, used: usage.used, limit: usage.limit, remaining: usage.remaining)

        let windowKind = kind.map(windowKindEnum) ?? .custom
        return QuotaWindow(
            id: window.id,
            kind: windowKind,
            title: window.title,
            group: window.group,
            usedFraction: usage.fraction,
            resetsAt: resetsAt,
            duration: duration,
            isDisabled: false,
            note: note
        )
    }

    private struct UsageValues {
        var used: Double?
        var limit: Double?
        var remaining: Double?
        var fraction: Double
    }

    private static func resolveUsedFraction(
        _ window: DeclarativeDefinition.Window,
        responses: [String: JSONValue],
        settings: [String: String],
        defaultRequestID: String?
    ) -> UsageValues? {
        let used = window.used.flatMap { numericValue($0, responses: responses, settings: settings, defaultRequestID: defaultRequestID) }
        let limit = window.limit.flatMap { numericValue($0, responses: responses, settings: settings, defaultRequestID: defaultRequestID) }
        let remaining = window.remaining.flatMap { numericValue($0, responses: responses, settings: settings, defaultRequestID: defaultRequestID) }

        if let percentUsed = window.percentUsed.flatMap({ numericValue($0, responses: responses, settings: settings, defaultRequestID: defaultRequestID) }) {
            return UsageValues(used: used, limit: limit, remaining: remaining, fraction: clampFraction(percentUsed / 100))
        }
        if let percentRemaining = window.percentRemaining.flatMap({ numericValue($0, responses: responses, settings: settings, defaultRequestID: defaultRequestID) }) {
            return UsageValues(used: used, limit: limit, remaining: remaining, fraction: clampFraction(1 - (percentRemaining / 100)))
        }
        if let fractionUsed = window.fractionUsed.flatMap({ numericValue($0, responses: responses, settings: settings, defaultRequestID: defaultRequestID) }) {
            return UsageValues(used: used, limit: limit, remaining: remaining, fraction: clampFraction(fractionUsed))
        }
        if let fractionRemaining = window.fractionRemaining.flatMap({ numericValue($0, responses: responses, settings: settings, defaultRequestID: defaultRequestID) }) {
            return UsageValues(used: used, limit: limit, remaining: remaining, fraction: clampFraction(1 - fractionRemaining))
        }
        if let used, let limit, limit > 0 {
            let raw = used / limit
            let fraction = raw.isFinite ? clampFraction(raw) : (used > 0 ? 1 : 0)
            let rem = (limit - used).isFinite ? max(0, limit - used) : nil
            return UsageValues(used: used, limit: limit, remaining: rem, fraction: fraction)
        }
        if let remaining, let limit, limit > 0 {
            let rawRemaining = remaining / limit
            let fraction = rawRemaining.isFinite ? clampFraction(1 - rawRemaining) : 0
            let usedValue = (limit - remaining).isFinite ? limit - remaining : nil
            return UsageValues(used: usedValue, limit: limit, remaining: max(0, remaining), fraction: fraction)
        }
        return nil
    }

    private static func clampFraction(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(1, max(0, value))
    }

    private static func windowKindEnum(_ kind: String) -> WindowKind {
        switch kind {
        case "fiveHour": return .fiveHour
        case "daily": return .daily
        case "weekly": return .weekly
        case "monthly": return .monthly
        default: return .custom
        }
    }

    private static func resolveWindowKind(
        _ window: DeclarativeDefinition.Window,
        responses: [String: JSONValue],
        settings: [String: String],
        defaultRequestID: String?
    ) -> String? {
        if let kindFrom = window.kindFrom {
            let requestID = kindFrom.from ?? defaultRequestID
            guard let requestID, let root = responses[requestID],
                  let raw = value(at: kindFrom.path, in: root, settings: settings),
                  let text = textForValue(raw),
                  let mapped = kindFrom.map[text] else { return nil }
            return mapped
        }
        return window.kind
    }

    private static func resolveReset(
        _ reset: DeclarativeDefinition.ResetSource?,
        responses: [String: JSONValue],
        settings: [String: String],
        now: Date,
        defaultRequestID: String?
    ) -> Date? {
        guard let reset else { return nil }
        let date: Date?
        switch reset.source {
        case .rule(let rule):
            date = resolveResetRule(rule, now: now)
        case .path(let from, let path, let format):
            let requestID = from ?? defaultRequestID
            guard let requestID, let root = responses[requestID],
                  let raw = value(at: path, in: root, settings: settings) else { return nil }
            date = parseResetDate(raw, format: format)
        }
        guard let date, date > now else { return nil }
        return date
    }

    private static func resolveResetRule(_ rule: DeclarativeDefinition.ResetSource.Rule, now: Date) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        switch rule {
        case .nextMidnightUTC:
            guard let start = calendar.dateInterval(of: .day, for: now)?.start else { return nil }
            return calendar.date(byAdding: .day, value: 1, to: start)
        case .startOfNextMonthUTC:
            let comps = calendar.dateComponents([.year, .month], from: now)
            guard let start = calendar.date(from: comps) else { return nil }
            return calendar.date(byAdding: .month, value: 1, to: start)
        }
    }

    private static func parseResetDate(_ value: JSONValue, format: DeclarativeDefinition.ResetSource.Format) -> Date? {
        switch format {
        case .rfc3339:
            guard let text = value.stringValue else { return nil }
            return parseRFC3339(text)
        case .epochSeconds:
            guard let number = value.doubleValue, number.isFinite else { return nil }
            return Date(timeIntervalSince1970: number)
        case .epochMilliseconds:
            guard let number = value.doubleValue, number.isFinite else { return nil }
            return Date(timeIntervalSince1970: number / 1000)
        }
    }

    private static func parseRFC3339(_ text: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: text)
    }

    private static func resolveDuration(window: DeclarativeDefinition.Window, kind: String?, resetsAt: Date?, now: Date) -> TimeInterval? {
        if let periodSeconds = window.periodSeconds { return TimeInterval(periodSeconds) }
        switch kind {
        case "fiveHour": return 18_000
        case "daily": return 86_400
        case "weekly": return 604_800
        case "monthly":
            if let resetsAt {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
                if let interval = calendar.dateInterval(of: .month, for: resetsAt.addingTimeInterval(-1)) {
                    return interval.duration
                }
                // fallback: length of the month ending at reset
                if let start = calendar.date(byAdding: .month, value: -1, to: resetsAt) {
                    return resetsAt.timeIntervalSince(start)
                }
            }
            return 2_592_000
        default:
            return nil
        }
    }

    private static func resolveNote(_ template: String?, used: Double?, limit: Double?, remaining: Double?) -> String? {
        guard let template else { return nil }
        var result = template
        let replacements: [(String, Double?)] = [("{{used}}", used), ("{{limit}}", limit), ("{{remaining}}", remaining)]
        for (token, value) in replacements {
            guard result.contains(token) else { continue }
            guard let value else { return nil }
            result = result.replacingOccurrences(of: token, with: compact(value))
        }
        return result
    }

    private static func capitalizeFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return String(first).uppercased() + String(text.dropFirst())
    }
}

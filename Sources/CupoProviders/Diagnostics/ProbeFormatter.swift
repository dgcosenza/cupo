import Foundation
import CupoCore

/// Renders probe results as the text report or as one JSON array.
///
/// Every function here is pure: it reads no system state and prints nothing. The whole report is filtered before it is
/// returned, so a credential-shaped value in an error message, a label, a fact or a note cannot reach the terminal.
enum ProbeFormatter {
    /// The text report: one block per provider, blocks separated by a blank line. Empty when there are no entries.
    static func text(_ entries: [ProbeEntry], now: Date, showAccount: Bool) -> String {
        guard !entries.isEmpty else { return "" }
        let blocks = entries.map { entry in
            textLines(for: entry, now: now, showAccount: showAccount).joined(separator: "\n")
        }
        return SecretRedactor.redact(blocks.joined(separator: "\n\n") + "\n")
    }

    /// The JSON report: one array with one object per provider. `accountLabel` is present only with `showAccount`.
    static func json(_ entries: [ProbeEntry], showAccount: Bool) -> String {
        let objects: [Any] = entries.map { jsonObject(for: $0, showAccount: showAccount) }
        // Every value is a string, a boolean, a finite number, null, or an array or object of those, so
        // serialization cannot fail; the fallback only keeps the output a valid JSON array.
        let data = (try? JSONSerialization.data(withJSONObject: objects, options: [.prettyPrinted, .sortedKeys]))
            ?? Data("[]".utf8)
        return SecretRedactor.redact(String(decoding: data, as: UTF8.self) + "\n")
    }

    /// The name of a `ProviderError` case, as the report shows it.
    static func errorCaseName(_ error: ProviderError) -> String {
        switch error {
        case .notInstalled: return "notInstalled"
        case .needsAuthentication: return "needsAuthentication"
        case .unavailable: return "unavailable"
        case .rateLimited: return "rateLimited"
        case .network: return "network"
        case .invalidResponse: return "invalidResponse"
        }
    }

    /// An ISO 8601 UTC time. The text report keeps whole seconds; the JSON keeps milliseconds.
    static func isoString(_ date: Date, fractionalSeconds: Bool = false) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = fractionalSeconds
            ? [.withInternetDateTime, .withFractionalSeconds]
            : [.withInternetDateTime]
        return formatter.string(from: date)
    }

    // MARK: Text

    /// The lines of one provider’s block. The account label, when requested, comes right after the detection line.
    private static func textLines(for entry: ProbeEntry, now: Date, showAccount: Bool) -> [String] {
        let reading = try? entry.outcome.get()
        var lines = ["\(entry.name) (\(entry.kind.rawValue))"]
        let verdict = entry.detection.isDetected ? "yes" : "no"
        lines.append("  Detected: \(verdict). \(entry.detection.summary)")
        if showAccount {
            lines.append("  Account: \(reading?.accountLabel ?? "not reported")")
        }
        if case .failure(let error) = entry.outcome {
            lines.append("  Error: \(errorCaseName(error))")
            lines.append("  Message: \(error.message)")
        }
        if let reading {
            lines.append("  Plan: \(reading.planName ?? "not reported")")
            lines.append("  Source: \(reading.source.rawValue)")
            if let dataAsOf = reading.dataAsOf {
                lines.append("  Data as of: \(isoString(dataAsOf))")
            }
            if reading.windows.isEmpty {
                lines.append("  Windows: none")
            } else {
                lines.append("  Windows:")
                lines += reading.windows.map { "    " + windowText($0, now: now) }
            }
            if reading.facts.isEmpty {
                lines.append("  Facts: none")
            } else {
                lines.append("  Facts:")
                lines += reading.facts.map { "    \($0.label): \($0.value)" }
            }
        }
        return lines
    }

    /// One window on one line: its title (with its group), the percent used and left or, without a current reading, the
    /// reading's state; the reset time at its nearest whole minute in ISO 8601 with a countdown to that minute (or "reset
    /// unknown"); the token figures when the reading has them; and the provider’s note.
    private static func windowText(_ window: QuotaWindow, now: Date) -> String {
        let title = window.group.map { "[\($0)] \(window.title)" } ?? window.title
        var parts = [title]
        if window.hasCurrentReading {
            parts.append("used \(PercentFormatter.percent(window.usedFraction))")
            parts.append("left \(PercentFormatter.percent(window.remainingFraction))")
        } else {
            // The fraction of such a window is zero by definition, and a zero would read as "nothing used", so the state is shown instead.
            parts.append("reading \(window.reading.rawValue)")
        }
        if let resetsAt = window.resetsAt {
            // Shown at its nearest whole minute, as the app shows it (`ResetInstant`), so that the time and the countdown agree.
            let reset = ResetInstant.rounded(resetsAt)
            parts.append("resets \(isoString(reset)) (\(CountdownFormatter.string(from: now, to: reset)))")
        } else {
            parts.append("reset unknown")
        }
        // The app attaches token figures from the local logs after a provider has read the windows, so a provider's
        // reading usually carries none and the probe prints them only when it does.
        if let used = window.tokensUsed {
            parts.append("tokens used \(TokenFormatter.string(used))")
        }
        if let left = window.estimatedTokensLeft {
            // A remainder of a budget the user set is exact; any other remainder is an estimate, and it is marked as one.
            parts.append(window.tokensLeftIsExact
                ? "\(TokenFormatter.string(left)) tokens left (exact)"
                : "≈ \(TokenFormatter.string(left)) tokens left")
        }
        if let note = window.note {
            parts.append(note)
        }
        return parts.joined(separator: " | ")
    }

    // MARK: JSON

    /// The object of one provider. Its keys are the same whether or not a reading exists; absent values are `null`.
    private static func jsonObject(for entry: ProbeEntry, showAccount: Bool) -> [String: Any] {
        var object: [String: Any] = [
            "kind": entry.kind.rawValue,
            "name": entry.name,
            "detected": entry.detection.isDetected,
            "detection": entry.detection.summary,
            "error": NSNull(),
            "plan": NSNull(),
            "source": NSNull(),
            "dataAsOf": NSNull(),
            "windows": [Any](),
            "facts": [Any](),
        ]
        if case .failure(let error) = entry.outcome {
            object["error"] = ["case": errorCaseName(error), "message": error.message]
        }
        let reading = try? entry.outcome.get()
        if let reading {
            object["plan"] = orNull(reading.planName)
            object["source"] = reading.source.rawValue
            object["dataAsOf"] = orNull(reading.dataAsOf.map { isoString($0, fractionalSeconds: true) })
            object["windows"] = reading.windows.map(windowObject)
            object["facts"] = reading.facts.map { ["label": $0.label, "value": $0.value] }
        }
        if showAccount {
            object["accountLabel"] = orNull(reading?.accountLabel)
        }
        return object
    }

    /// One window as JSON. A window without a current reading has a used fraction of zero, which means unknown, so its remaining
    /// share is `null` rather than 1, which would read as nothing used.
    private static func windowObject(_ window: QuotaWindow) -> [String: Any] {
        [
            "id": window.id,
            "kind": window.kind.rawValue,
            "title": window.title,
            "group": orNull(window.group),
            "usedFraction": window.usedFraction,
            "remainingFraction": orNullNumber(window.hasCurrentReading ? window.remainingFraction : nil),
            "resetsAt": orNull(window.resetsAt.map { isoString($0, fractionalSeconds: true) }),
            "duration": orNullNumber(window.duration),
            "isDisabled": window.isDisabled,
            "reading": window.reading.rawValue,
            "tokensUsed": orNullCount(window.tokensUsed),
            "estimatedTokensLeft": orNullCount(window.estimatedTokensLeft),
            "tokensLeftIsExact": window.tokensLeftIsExact,
            "note": orNull(window.note),
        ]
    }

    private static func orNull(_ value: String?) -> Any {
        guard let value else { return NSNull() }
        return value
    }

    /// A token count as a whole number; an absent count is `null`.
    private static func orNullCount(_ value: Int?) -> Any {
        guard let value else { return NSNull() }
        return value
    }

    /// A number that JSON can carry; a missing or non-finite value is `null`.
    private static func orNullNumber(_ value: Double?) -> Any {
        guard let value, value.isFinite else { return NSNull() }
        return value
    }
}

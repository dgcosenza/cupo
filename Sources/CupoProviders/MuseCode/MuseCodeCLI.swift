import Foundation
import CupoCore

/// Runs `muse usage` with fixed argv and parses either JSON or human-readable text output.
enum MuseCodeCLI {
    static let arguments = ["usage"]
    static let timeout: TimeInterval = 15

    /// Executes `muse usage` and parses its output. Returns `nil` when the CLI fails or prints no usable usage data,
    /// allowing the provider to fall through cleanly to local session logs or manual tracking.
    static func fetch(
        executable: URL,
        account: AgentAccount,
        in environment: ProviderEnvironment
    ) async throws -> ProviderReading? {
        let output: ProcessOutput
        do {
            output = try await environment.processes.run(
                executable: executable,
                arguments: arguments,
                stdin: nil,
                timeout: timeout
            )
        } catch let error as CancellationError {
            throw error
        } catch {
            return nil
        }

        guard output.exitCode == 0 else { return nil }
        return parseOutput(
            output.stdoutString,
            configuredPlan: account.setting(ProviderSettingKey.planName),
            now: environment.now()
        )
    }

    /// Parses stdout from `muse usage`, supporting both JSON payloads and human-readable CLI text.
    static func parseOutput(_ rawText: String, configuredPlan: String? = nil, now: Date) -> ProviderReading? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Direct JSON object (or JSON line embedded in stdout)
        if let jsonValue = extractJSONObject(from: trimmed),
           let reading = try? MuseCodeAPI.mapReading(
               from: jsonValue,
               credential: nil,
               configuredPlan: configuredPlan,
               now: now,
               source: .cliBridge
           ) {
            return reading
        }

        // 2. Human-readable CLI text output
        return parseTextOutput(trimmed, configuredPlan: configuredPlan, now: now)
    }

    private static func extractJSONObject(from text: String) -> JSONValue? {
        if text.hasPrefix("{"), let value = try? JSONValue.parse(text), value.objectValue != nil {
            return value
        }
        for line in text.split(whereSeparator: \.isNewline) {
            let candidate = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if candidate.hasPrefix("{"), let value = try? JSONValue.parse(candidate), value.objectValue != nil {
                return value
            }
        }
        return nil
    }

    private static func parseTextOutput(_ text: String, configuredPlan: String?, now: Date) -> ProviderReading? {
        var planName: String?
        var windows: [QuotaWindow] = []
        var facts: [UsageFact] = []
        var seenIDs = Set<String>()

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = stripANSI(String(rawLine)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let lower = line.lowercased()

            if planName == nil, let parsedPlan = parsePlanLine(line, lower: lower) {
                planName = parsedPlan
            }

            if let reqs = parseRequestsRemaining(line, lower: lower) {
                facts.append(UsageFact(label: MuseCodeMessages.requestsRemainingLabel, value: reqs))
                continue
            }

            if let window = parseWindowLine(line, lower: lower, now: now), seenIDs.insert(window.id).inserted {
                windows.append(window)
            }
        }

        guard !windows.isEmpty else { return nil }
        return ProviderReading(
            windows: windows,
            planName: planName ?? MuseCodeTier.normalize(configuredPlan),
            accountLabel: nil,
            facts: facts,
            source: .cliBridge,
            dataAsOf: nil
        )
    }

    private static func parsePlanLine(_ line: String, lower: String) -> String? {
        for prefix in ["tier:", "plan:", "subscription:"] {
            if let range = lower.range(of: prefix) {
                let tail = String(line[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                let firstSegment = tail.split(whereSeparator: { $0 == "|" || $0 == "·" || $0 == "(" }).first.map(String.init) ?? tail
                return MuseCodeTier.normalize(firstSegment)
            }
        }
        return nil
    }

    private static func parseRequestsRemaining(_ line: String, lower: String) -> String? {
        guard lower.contains("requests remaining") || lower.contains("remaining requests") else { return nil }
        guard let regex = try? NSRegularExpression(pattern: #"(\d+)\s*(?:of|/)\s*(\d+)|\b(\d+)\b"#),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else {
            return nil
        }
        if let first = substring(line, match.range(at: 1)), let second = substring(line, match.range(at: 2)) {
            return "\(first) of \(second)"
        }
        return substring(line, match.range(at: 3))
    }

    private static func parseWindowLine(_ line: String, lower: String, now: Date) -> QuotaWindow? {
        let isFiveHour = lower.contains("5-hour") || lower.contains("5 hour") || lower.contains("5h") || lower.contains("session")
        let isWeekly = lower.contains("weekly") || lower.contains("7-day") || lower.contains("7 day") || lower.contains("7d")
        guard isFiveHour || isWeekly else { return nil }

        guard let percent = extractPercent(from: line) else { return nil }
        let isRemaining = lower.contains("remaining") || lower.contains("left")
        let usedFraction = QuotaWindow.clamp(isRemaining ? (100.0 - percent) / 100.0 : percent / 100.0)
        let resetsAt = extractReset(from: line, now: now)

        if isWeekly && !isFiveHour {
            return QuotaWindow(
                id: StandardWindow.weekly.id,
                kind: .weekly,
                title: StandardWindow.weekly.title,
                usedFraction: usedFraction,
                resetsAt: resetsAt,
                duration: MuseCodeAPI.defaultWeeklySeconds
            )
        }
        return QuotaWindow(
            id: StandardWindow.fiveHour.id,
            kind: .fiveHour,
            title: StandardWindow.fiveHour.title,
            usedFraction: usedFraction,
            resetsAt: resetsAt,
            duration: MuseCodeAPI.defaultWindowSeconds
        )
    }

    private static func extractPercent(from line: String) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)\s*%"#),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let raw = substring(line, match.range(at: 1)),
              let value = Double(raw), value.isFinite else {
            return nil
        }
        return value
    }

    static func extractReset(from line: String, now: Date) -> Date? {
        // Check ISO-8601 timestamp first
        if let isoRegex = try? NSRegularExpression(pattern: #"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})"#),
           let match = isoRegex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
           let raw = substring(line, match.range(at: 0)),
           let date = FlexibleDateParser.parse(raw) {
            return date
        }

        // Look for relative reset duration after "reset" / "resets in"
        let searchRange: Substring
        if let resetIdx = line.lowercased().range(of: "reset") {
            searchRange = line[resetIdx.lowerBound...]
        } else {
            searchRange = line[...]
        }
        let target = String(searchRange)
        if let seconds = parseDurationSeconds(target), seconds > 0 {
            return now.addingTimeInterval(seconds)
        }
        return nil
    }

    /// Parses human-readable duration spans such as `4d 6h 15m`, `2h 30m`, `45m`, or `90s`.
    static func parseDurationSeconds(_ text: String) -> TimeInterval? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d+)\s*(d|day|days|h|hr|hrs|hour|hours|m|min|mins|minute|minutes|s|sec|secs|second|seconds)\b"#, options: [.caseInsensitive]) else {
            return nil
        }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty else { return nil }
        var total: TimeInterval = 0
        for match in matches {
            guard let numText = substring(text, match.range(at: 1)),
                  let value = Double(numText),
                  let unit = substring(text, match.range(at: 2))?.lowercased() else {
                continue
            }
            if unit.hasPrefix("d") {
                total += value * 86_400
            } else if unit.hasPrefix("h") {
                total += value * 3_600
            } else if unit.hasPrefix("m") {
                total += value * 60
            } else if unit.hasPrefix("s") {
                total += value
            }
        }
        return total > 0 ? total : nil
    }

    private static func stripANSI(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"\u{001B}\[[0-9;]*[A-Za-z]"#) else {
            return text
        }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
    }

    private static func substring(_ text: String, _ nsRange: NSRange) -> String? {
        guard nsRange.location != NSNotFound, let range = Range(nsRange, in: text) else {
            return nil
        }
        return String(text[range])
    }
}

import Foundation
import CupoCore

/// Renders the token counts as the text report or as one JSON array. The input holds counts only: no path, no session
/// identifier and no line of a log, so none of them can reach the output.
enum ProbeTokenFormatter {
    /// The text report: one block per agent, blocks separated by a blank line. Empty when there are no entries.
    static func text(_ entries: [ProbeTokenEntry]) -> String {
        guard !entries.isEmpty else { return "" }
        return SecretRedactor.redact(entries.map(block).joined(separator: "\n\n") + "\n")
    }

    /// The JSON report: one array with one object per agent. Counts are whole numbers, and `seconds` is rounded to hundredths.
    static func json(_ entries: [ProbeTokenEntry]) -> String {
        let objects: [Any] = entries.map(jsonObject)
        // Every value is a string, a whole number, a finite number, or an array or object of those, so serialization cannot
        // fail; the fallback only keeps the output a valid JSON array.
        let data = (try? JSONSerialization.data(withJSONObject: objects, options: [.prettyPrinted, .sortedKeys]))
            ?? Data("[]".utf8)
        return SecretRedactor.redact(String(decoding: data, as: UTF8.self) + "\n")
    }

    /// Seconds with two decimals, always written with a period. A negative or non-finite value reads as zero.
    static func seconds(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), clampedSeconds(value))
    }

    /// `value` without a negative or non-finite part.
    private static func clampedSeconds(_ value: Double) -> Double {
        value.isFinite ? max(0, value) : 0
    }

    /// The lines of one agent: its name, the log files considered, the calls and the time, then how the count ended.
    private static func block(_ entry: ProbeTokenEntry) -> String {
        var lines = ["\(entry.name) (\(entry.kind.rawValue))"]
        lines.append("  Log files considered: \(entry.logFiles)")
        lines.append("  Calls: \(entry.calls), time: \(seconds(entry.seconds)) s")
        switch entry.status {
        case .complete:
            for (window, tally) in zip(ProbeTokenWindow.allCases, entry.tallies) {
                lines.append("  \(window.label)")
                lines += rows(of: tally)
            }
        case .noReadableLogs:
            lines.append("  No readable log files.")
        case .incomplete:
            lines.append("  The count did not finish: the logs still hold unread data after \(ProbeTokenRunner.maximumCalls) calls. No figures are shown.")
        }
        return lines.joined(separator: "\n")
    }

    /// The five figures of one interval. Each count is written exactly and then in the form the app uses, such as `1200 (1.2k)`.
    private static func rows(of tally: TokenTally) -> [String] {
        let figures: [(label: String, count: Int)] = [
            ("Input", tally.input),
            ("Output", tally.output),
            ("Cache read", tally.cacheRead),
            ("Cache write", tally.cacheWrite),
            ("Total", tally.total),
        ]
        return figures.map { "    \($0.label): \($0.count) (\(TokenFormatter.string($0.count)))" }
    }

    /// The object of one agent. Its keys are the same whatever the outcome, and `intervals` is empty unless the count completed.
    private static func jsonObject(_ entry: ProbeTokenEntry) -> [String: Any] {
        [
            "kind": entry.kind.rawValue,
            "name": entry.name,
            "status": entry.status.rawValue,
            "logFiles": entry.logFiles,
            "calls": entry.calls,
            "seconds": (clampedSeconds(entry.seconds) * 100).rounded() / 100,
            "intervals": intervals(of: entry),
        ]
    }

    /// One object per interval with its five counts, in the order of the text report.
    private static func intervals(of entry: ProbeTokenEntry) -> [[String: Any]] {
        guard entry.status == .complete else { return [] }
        return zip(ProbeTokenWindow.allCases, entry.tallies).map { window, tally in
            [
                "interval": window.jsonName,
                "input": tally.input,
                "output": tally.output,
                "cacheRead": tally.cacheRead,
                "cacheWrite": tally.cacheWrite,
                "total": tally.total,
            ]
        }
    }
}

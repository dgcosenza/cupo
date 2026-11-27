import Foundation
import CupoCore

/// The newest rate-limit failure in OpenCode's log. OpenCode reports no quota for its free models, so a failed request
/// that says "Rate limit exceeded" is the only local trace of a limit that its database cannot show.
struct OpenCodeRateLimit: Equatable {
    /// When the failure was logged.
    var date: Date
    /// The model of the failed request, when the log line names one.
    var modelID: String?
}

/// Reads OpenCode's log from its end: only the newest rate-limit failure matters, and the log can be tens of megabytes.
enum OpenCodeLog {
    /// The words every rate-limit failure line contains, for both the free-model and the free-request limits.
    static let marker = "Rate limit exceeded"
    /// The level every rate-limit failure line is logged at. The marker also occurs in the commands the log records,
    /// which are logged at other levels, so the level keeps those lines out.
    static let level = "level=ERROR"
    /// The oldest a failure may be to still become a fact: one day.
    static let factWindow: TimeInterval = 24 * 3600
    /// The most of the log one scan reads, in bytes, walking backwards from its end. A failure further back than this
    /// reads as no failure.
    static let maximumScanBytes = 16 << 20
    /// The bytes read in one step of the walk.
    static let chunkBytes = 1 << 20

    /// The newest rate-limit failure in `log`, or `nil` when the log is missing, cannot be read, or holds no failure
    /// line. Never throws: the log only adds a fact.
    static func newestRateLimit(at log: URL, in environment: ProviderEnvironment) -> OpenCodeRateLimit? {
        guard let size = environment.files.fileSize(of: log), size > 0 else { return nil }
        var end = size
        var scanned: UInt64 = 0
        var carry = ""
        while scanned < UInt64(maximumScanBytes), end > 0 {
            let length = Int(min(UInt64(chunkBytes), end))
            let start = end - UInt64(length)
            guard let data = try? environment.files.read(from: log, offset: start, maxLength: length) else { return nil }
            var lines = String(decoding: data, as: UTF8.self)
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map(String.init)
            if !carry.isEmpty, !lines.isEmpty {
                lines[lines.count - 1] += carry
            }
            carry = firstLineIsPartial(start: start, of: log, in: environment) ? (lines.first ?? "") : ""
            for line in lines.reversed() {
                if let failure = rateLimit(inLine: line) {
                    return failure
                }
            }
            scanned += UInt64(length)
            end = start
        }
        return nil
    }

    /// The failure of one log line, or `nil` when the line is not a rate-limit failure or its time cannot be read.
    static func rateLimit(inLine line: String) -> OpenCodeRateLimit? {
        guard line.contains(marker), line.contains(level) else { return nil }
        guard let stamp = field("timestamp", in: line), let date = FlexibleDateParser.parse(stamp) else { return nil }
        return OpenCodeRateLimit(date: date, modelID: field("modelID", in: line))
    }

    /// `true` when the byte before `start` is not a newline, so the first line of a chunk that begins at `start`
    /// continues a line of an earlier chunk.
    private static func firstLineIsPartial(start: UInt64, of log: URL, in environment: ProviderEnvironment) -> Bool {
        guard start > 0 else { return false }
        guard let previous = try? environment.files.read(from: log, offset: start - 1, maxLength: 1) else { return true }
        return previous != Data([0x0A])
    }

    /// The value of the logfmt field `name` in `line`: a quoted string, or an unquoted run up to white space. `nil` when
    /// the line has no such field or its value is blank.
    private static func field(_ name: String, in line: String) -> String? {
        let needle = name + "="
        var search = line.startIndex
        while let range = line.range(of: needle, range: search..<line.endIndex) {
            let startsTheLine = range.lowerBound == line.startIndex
            let followsSpace = !startsTheLine && line[line.index(before: range.lowerBound)].isWhitespace
            if startsTheLine || followsSpace {
                return value(startingAt: range.upperBound, in: line)
            }
            search = range.upperBound
        }
        return nil
    }

    /// The value that starts at `start`: a quoted string up to its closing quote, or an unquoted run up to white space.
    private static func value(startingAt start: String.Index, in line: String) -> String? {
        if start < line.endIndex, line[start] == "\"" {
            let quoted = line.index(after: start)
            guard let closing = line[quoted...].firstIndex(of: "\"") else { return nil }
            return quoted < closing ? String(line[quoted..<closing]) : nil
        }
        let end = line[start...].firstIndex(where: { $0.isWhitespace }) ?? line.endIndex
        return start < end ? String(line[start..<end]) : nil
    }
}

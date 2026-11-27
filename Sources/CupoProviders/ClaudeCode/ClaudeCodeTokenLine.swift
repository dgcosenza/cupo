import Foundation
import CupoCore

/// Reads the token usage of one line of a Claude Code session log.
///
/// A byte search rejects most lines before anything is parsed. A line that passes is parsed with `JSONValue`, and only
/// its timestamp, its message identifier and its four token counts are kept.
enum ClaudeCodeTokenLine {
    /// The sample an assistant message carries, or `nil` for a line that reports no usage or cannot be read.
    static func sample(fromLine line: String) -> TokenSample? {
        guard contains(assistantMarker, in: line), contains(usageMarker, in: line) else { return nil }
        guard let document = try? JSONValue.parse(line),
              document["type"].stringValue == "assistant",
              let timestamp = FlexibleDateParser.date(from: document["timestamp"]) else {
            return nil
        }
        let message = document["message"]
        let usage = message["usage"]
        let counts = [
            usage["input_tokens"],
            usage["output_tokens"],
            usage["cache_creation_input_tokens"],
            usage["cache_read_input_tokens"],
        ]
        // A line whose usage holds no number at all carries no sample. A missing number counts as zero.
        guard counts.contains(where: { $0.doubleValue != nil }) else { return nil }
        let tally = TokenTally(
            input: tokenCount(usage["input_tokens"]),
            output: tokenCount(usage["output_tokens"]),
            cacheRead: tokenCount(usage["cache_read_input_tokens"]),
            cacheWrite: tokenCount(usage["cache_creation_input_tokens"])
        )
        return TokenSample(timestamp: timestamp, tally: tally, id: message["id"].nonBlankText)
    }

    /// `"type":"assistant"`, written the way Claude Code writes its compact log lines.
    private static let assistantMarker: StaticString = "\"type\":\"assistant\""
    private static let usageMarker: StaticString = "\"usage\""

    /// The largest count one request can plausibly report. A larger value counts as zero, so one damaged number cannot
    /// overflow a sum of tallies.
    private static let maximumTokenCount = 1_000_000_000_000

    /// The whole-number count a usage field holds, or zero when it is absent, fractional, negative or implausibly large.
    private static func tokenCount(_ value: JSONValue) -> Int {
        guard let count = value.intValue, (0...maximumTokenCount).contains(count) else { return 0 }
        return count
    }

    /// `true` when the UTF-8 bytes of `text` contain `marker`. Byte search keeps a long line cheap to reject.
    private static func contains(_ marker: StaticString, in text: String) -> Bool {
        var text = text
        return text.withUTF8 { haystack in
            marker.withUTF8Buffer { needle in
                guard let haystackBase = haystack.baseAddress, let needleBase = needle.baseAddress,
                      needle.count <= haystack.count else {
                    return false
                }
                return memmem(haystackBase, haystack.count, needleBase, needle.count) != nil
            }
        }
    }
}

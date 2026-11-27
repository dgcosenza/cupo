import Foundation
import CupoCore

/// Reads the token usage of one `token_count` event of a Codex rollout log.
///
/// A byte search rejects most lines before anything is parsed. A line that passes is parsed with `JSONValue`, and only
/// its timestamp, its running total and its token counts are kept. Codex reports cached input inside the input count,
/// so the cached part is split out of it; its output count already includes the reasoning tokens.
enum CodexTokenLine {
    /// The sample of a `token_count` event that reports the usage of its last request, or `nil` for every other line.
    static func sample(fromLine line: String) -> TokenSample? {
        guard contains(tokenCountMarker, in: line) else { return nil }
        guard let document = try? JSONValue.parse(line),
              let timestamp = FlexibleDateParser.date(from: document["timestamp"]) else {
            return nil
        }
        let payload = document["payload"]
        guard payload["type"].stringValue == "token_count" else { return nil }
        let info = payload["info"]
        let last = info["last_token_usage"]
        let counts = [
            last["input_tokens"],
            last["cached_input_tokens"],
            last["output_tokens"],
            last["cache_write_input_tokens"],
        ]
        // An event whose info is null, or whose last request holds no number, carries no sample.
        guard counts.contains(where: { $0.doubleValue != nil }) else { return nil }
        let input = tokenCount(last["input_tokens"])
        let cached = tokenCount(last["cached_input_tokens"])
        let tally = TokenTally(
            input: max(0, input - cached),
            output: tokenCount(last["output_tokens"]),
            cacheRead: cached,
            cacheWrite: tokenCount(last["cache_write_input_tokens"])
        )
        // The running total is unchanged when the log repeats an event, so it identifies the event.
        let runningTotal = info["total_token_usage"]["total_tokens"].intValue.map { String($0) }
        return TokenSample(timestamp: timestamp, tally: tally, id: runningTotal)
    }

    /// `"token_count"`, the event type that every usage event carries.
    private static let tokenCountMarker: StaticString = "\"token_count\""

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

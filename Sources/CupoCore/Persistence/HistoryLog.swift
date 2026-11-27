import Foundation

/// The line format of one account’s usage history: one JSON object per line, in the order the samples were recorded.
enum HistoryLog {
    private static let lineBreak = UInt8(ascii: "\n")
    private static let carriageReturn = UInt8(ascii: "\r")

    /// Decodes every line of a history file. A line that does not decode is left out and counted as skipped, and
    /// blank lines are ignored. A torn last line from an interrupted write is one such line.
    static func decode(_ data: Data) -> DecodedDocument<[HistoryPoint]> {
        let decoder = JSONDocumentStore.makeDecoder()
        var points: [HistoryPoint] = []
        var skipped = 0
        for line in data.split(separator: lineBreak) {
            let content = line.last == carriageReturn ? line.dropLast() : line
            guard !content.isEmpty else { continue }
            if let point = try? decoder.decode(HistoryPoint.self, from: content) {
                points.append(point)
            } else {
                skipped += 1
            }
        }
        return DecodedDocument(value: points, skippedEntries: skipped)
    }

    /// The bytes of `points`, one JSON object per line, each followed by a line break. Oldest first, as given.
    static func encode(_ points: [HistoryPoint]) throws -> Data {
        let encoder = JSONDocumentStore.makeLineEncoder()
        var data = Data()
        for point in points {
            data.append(try encoder.encode(point))
            data.append(lineBreak)
        }
        return data
    }
}

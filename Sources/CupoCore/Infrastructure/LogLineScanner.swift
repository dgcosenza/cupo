import Foundation

/// Splits the bytes of a growing log into complete lines, and says where the last complete line ends.
///
/// A line is complete once its line break has arrived. An unfinished line is not committed: the next read starts again
/// at `committedOffset`, so no byte is ever counted twice. A line longer than `maximumLineBytes` is skipped up to its
/// line break without being kept in memory, and `skipping` remembers that across calls.
struct LogLineScanner {
    private static let lineBreak = UInt8(ascii: "\n")

    /// The offset after the last complete line, or after the part of an over-long line that was skipped.
    private(set) var committedOffset: UInt64
    /// The offset of the next byte the scanner expects to be fed.
    private(set) var nextOffset: UInt64
    /// `true` while the bytes of an over-long line are being skipped, up to its line break.
    private(set) var skipping: Bool
    private let maximumLineBytes: Int
    /// The bytes of the line in progress, which start at `committedOffset`.
    private var pending = Data()

    /// A scanner whose next byte lies at `offset`, inside an over-long line when `skipping` is `true`.
    init(offset: UInt64, skipping: Bool, maximumLineBytes: Int) {
        committedOffset = offset
        nextOffset = offset
        self.skipping = skipping
        self.maximumLineBytes = maximumLineBytes
    }

    /// Consumes the next bytes of the log and passes each line that completes to `onLine`, without its line break.
    mutating func feed(_ chunk: Data, onLine: (Data) -> Void) {
        var start = chunk.startIndex
        while start < chunk.endIndex {
            guard let lineBreak = chunk[start...].firstIndex(of: Self.lineBreak) else {
                consumeUnfinished(chunk[start...])
                return
            }
            let part = chunk[start..<lineBreak]
            if skipping {
                skipping = false
            } else if pending.count + part.count <= maximumLineBytes {
                onLine(pending + part)
            }
            pending = Data()
            nextOffset += UInt64(part.count + 1)
            committedOffset = nextOffset
            start = chunk.index(after: lineBreak)
        }
    }

    /// Takes bytes that hold no line break yet. They are kept while the line is short enough, and dropped once it is not.
    private mutating func consumeUnfinished(_ rest: Data.SubSequence) {
        nextOffset += UInt64(rest.count)
        if skipping {
            committedOffset = nextOffset
        } else if pending.count + rest.count > maximumLineBytes {
            skipping = true
            pending = Data()
            committedOffset = nextOffset
        } else {
            pending.append(rest)
        }
    }
}

import Foundation

/// The saved token ledger: how far each log file has been read, the tokens of each minute in it and the largest tally
/// counted for each recent request. It is a cache of the agents’ own logs, so a document that cannot be decoded is
/// discarded, and the counts are taken again.
struct TokenLedgerDocument: Codable, Equatable {
    /// The format this build writes. A document of any other version is discarded and the logs are counted again. Version 1
    /// counted only the first line of each request that a log writes on several lines, which undercounted output. Version 2
    /// counts the largest tally of each request, so a ledger saved by version 1 is read again from the logs.
    static let currentVersion = 2

    /// The largest count the document keeps for one field of a minute or of an interval. Far above any real count, and
    /// small enough that the four fields of a tally can always be added without overflowing, whatever a log line says.
    static let countCeiling = Int.max / 8

    /// A count held to `0...countCeiling`.
    static func bounded(_ count: Int) -> Int {
        min(countCeiling, max(0, count))
    }

    /// The tally with every field held to `0...countCeiling`.
    static func bounded(_ tally: TokenTally) -> TokenTally {
        TokenTally(input: bounded(tally.input), output: bounded(tally.output),
                   cacheRead: bounded(tally.cacheRead), cacheWrite: bounded(tally.cacheWrite))
    }

    /// The sum of two tallies with every field held to `countCeiling`, so a corrupt count can never overflow a sum.
    static func sum(_ lhs: TokenTally, _ rhs: TokenTally) -> TokenTally {
        func add(_ left: Int, _ right: Int) -> Int { min(countCeiling, bounded(left) + bounded(right)) }
        return TokenTally(input: add(lhs.input, rhs.input), output: add(lhs.output, rhs.output),
                          cacheRead: add(lhs.cacheRead, rhs.cacheRead), cacheWrite: add(lhs.cacheWrite, rhs.cacheWrite))
    }

    /// The field-wise larger of two tallies.
    static func largest(_ lhs: TokenTally, _ rhs: TokenTally) -> TokenTally {
        TokenTally(input: max(lhs.input, rhs.input), output: max(lhs.output, rhs.output),
                   cacheRead: max(lhs.cacheRead, rhs.cacheRead), cacheWrite: max(lhs.cacheWrite, rhs.cacheWrite))
    }

    /// The field-wise amount by which `larger` exceeds `smaller`, never below zero.
    static func excess(of larger: TokenTally, over smaller: TokenTally) -> TokenTally {
        TokenTally(input: larger.input - smaller.input, output: larger.output - smaller.output,
                   cacheRead: larger.cacheRead - smaller.cacheRead, cacheWrite: larger.cacheWrite - smaller.cacheWrite)
    }

    var version = TokenLedgerDocument.currentVersion
    /// The state of each log file, keyed by the file’s path.
    var files: [String: TokenLedgerFile] = [:]

    /// The document in `data`, or `nil` when it cannot be decoded or has another version.
    static func decode(_ data: Data) -> TokenLedgerDocument? {
        guard let document = try? JSONDocumentStore.makeDecoder().decode(TokenLedgerDocument.self, from: data),
              document.version == currentVersion else {
            return nil
        }
        return document
    }

    /// The document as the bytes `FileAppStorage` saves.
    func encoded() throws -> Data {
        try JSONDocumentStore.makeEncoder().encode(self)
    }
}

/// What the ledger knows about one log file.
struct TokenLedgerFile: Equatable {
    /// The bytes read so far: up to the end of the last complete line, or of the part of an over-long line that was skipped.
    var offset: UInt64
    /// The size the file had when it was last read. A file that is smaller than this has been replaced.
    var size: UInt64
    /// The modification date the file had when it was last read. A file older than this has been replaced.
    var modifiedAt: Date
    /// The last time the file was listed for an account, which is what ages a file out of the ledger.
    var listedAt: Date
    /// `true` while the bytes of an over-long line are being skipped, up to the line’s end.
    var skippingLine: Bool
    /// The most recent requests that the log writes on several lines, oldest first, each with the largest tally counted for it.
    /// A line of a remembered request adds only what it raises that tally by.
    var recentRequests: [TokenLedgerRequest]
    /// The tokens of each minute, keyed by the minute since 1970. Only minutes with samples are present.
    var buckets: [Int64: TokenTally]
}

extension TokenLedgerFile: Codable {
    private enum CodingKeys: String, CodingKey {
        case offset, size, modifiedAt, listedAt, skippingLine, recentRequests, buckets
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        offset = try container.decode(UInt64.self, forKey: .offset)
        size = try container.decode(UInt64.self, forKey: .size)
        modifiedAt = try container.decode(Date.self, forKey: .modifiedAt)
        listedAt = try container.decode(Date.self, forKey: .listedAt)
        skippingLine = try container.decode(Bool.self, forKey: .skippingLine)
        recentRequests = try container.decode([TokenLedgerRequest].self, forKey: .recentRequests)
        let records = try container.decode([TokenLedgerBucket].self, forKey: .buckets)
        // A repeated minute, which a hand-edited file could hold, adds its tallies together rather than failing.
        buckets = records.reduce(into: [:]) { totals, record in
            totals[record.minute] = TokenLedgerDocument.sum(totals[record.minute] ?? .zero, record.tally)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(offset, forKey: .offset)
        try container.encode(size, forKey: .size)
        try container.encode(modifiedAt, forKey: .modifiedAt)
        try container.encode(listedAt, forKey: .listedAt)
        try container.encode(skippingLine, forKey: .skippingLine)
        try container.encode(recentRequests, forKey: .recentRequests)
        let records = buckets.sorted { $0.key < $1.key }.map { TokenLedgerBucket(minute: $0.key, tally: $0.value) }
        try container.encode(records, forKey: .buckets)
    }
}

/// One request that a log writes on several lines: its identifier, the minute of its first line, which holds the request’s
/// tokens in the ledger, and the largest tally seen for it so far.
struct TokenLedgerRequest: Codable, Equatable {
    var id: String
    var minute: Int64
    var tally: TokenTally
}

/// The tokens of one minute, as written into a ledger document.
struct TokenLedgerBucket: Codable, Equatable {
    /// The whole minutes since 1970 that the bucket covers.
    var minute: Int64
    var tally: TokenTally
}

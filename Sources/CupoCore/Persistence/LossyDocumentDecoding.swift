import Foundation

/// One entry of a stored list or map: its value when the entry decodes, and `nil` when it does not.
///
/// Decoding never throws, so the list or map around it goes on past an entry it cannot read. Without this one unknown
/// entry, such as an agent kind written by a newer version, would make the whole document unreadable.
struct LossyEntry<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

/// The decoders of the documents that are lists or maps of entries, read one entry at a time.
///
/// A document that is not JSON, or whose top level is not the expected list or map, fails as a whole and is quarantined.
enum EntryDecoders {
    /// `accounts.json`: every account that decodes, in the order stored.
    static func accounts(_ data: Data) throws -> DecodedDocument<[AgentAccount]> {
        try list(of: AgentAccount.self, in: data)
    }

    /// A history file: every point that decodes, in the order stored.
    static func history(_ data: Data) throws -> DecodedDocument<[HistoryPoint]> {
        try list(of: HistoryPoint.self, in: data)
    }

    /// `snapshots.json`: every snapshot whose key is an account identifier and whose value decodes.
    static func snapshots(_ data: Data) throws -> DecodedDocument<[UUID: UsageSnapshot]> {
        let entries = try JSONDocumentStore.makeDecoder().decode([String: LossyEntry<UsageSnapshot>].self, from: data)
        var snapshots: [UUID: UsageSnapshot] = [:]
        var skipped = 0
        // Sorted, so two keys that name the same identifier always settle the same way.
        for (key, entry) in entries.sorted(by: { $0.key < $1.key }) {
            guard let accountID = UUID(uuidString: key), let snapshot = entry.value else {
                skipped += 1
                continue
            }
            snapshots[accountID] = snapshot
        }
        return DecodedDocument(value: snapshots, skippedEntries: skipped)
    }

    private static func list<Value: Decodable>(of type: Value.Type, in data: Data) throws -> DecodedDocument<[Value]> {
        let entries = try JSONDocumentStore.makeDecoder().decode([LossyEntry<Value>].self, from: data)
        let values = entries.compactMap(\.value)
        return DecodedDocument(value: values, skippedEntries: entries.count - values.count)
    }
}

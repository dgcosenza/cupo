import Foundation

/// The on-disk shape of `snapshots.json`: one JSON object keyed by account identifier. It is only written here; reading
/// goes through `EntryDecoders.snapshots`, which skips the entries that do not decode.
///
/// The keys are written as strings explicitly, so the file does not depend on how the
/// JSON encoder treats dictionaries whose keys are not strings.
struct SnapshotDocument: Encodable {
    var snapshots: [UUID: UsageSnapshot]

    init(_ snapshots: [UUID: UsageSnapshot]) {
        self.snapshots = snapshots
    }

    func encode(to encoder: Encoder) throws {
        var raw: [String: UsageSnapshot] = [:]
        for (accountID, snapshot) in snapshots {
            raw[accountID.uuidString] = snapshot
        }
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }
}

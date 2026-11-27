import Foundation

/// Where each of Cupo’s documents lives inside the storage folder.
struct PersistedFiles: Sendable {
    let directory: URL

    var accounts: URL { directory.appendingPathComponent("accounts.json") }
    var snapshots: URL { directory.appendingPathComponent("snapshots.json") }
    var settings: URL { directory.appendingPathComponent("settings.json") }
    var notifications: URL { directory.appendingPathComponent("notifications.json") }
    /// The token counts of the agents’ local logs, which can always be counted again.
    var tokenLedger: URL { directory.appendingPathComponent("token-ledger.json") }

    /// The usage samples of one account: `history/<account uuid>.jsonl`, one JSON object per line.
    func history(accountID: UUID) -> URL {
        historyFolder.appendingPathComponent("\(accountID.uuidString).jsonl")
    }

    /// The history of one account in the earlier single-array format, `history/<account uuid>.json`. It is read once,
    /// merged into `history(accountID:)` and removed.
    func legacyHistory(accountID: UUID) -> URL {
        historyFolder.appendingPathComponent("\(accountID.uuidString).json")
    }

    private var historyFolder: URL {
        directory.appendingPathComponent("history", isDirectory: true)
    }
}

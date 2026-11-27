import Foundation

/// A saved copy of the user’s agents and settings, in one JSON document. It holds no sign-in token and no usage history:
/// the accounts name their data sources and their hand-entered windows, nowhere a credential.
public struct CupoBackup: Codable, Sendable, Equatable {
    /// The marker that identifies a Cupo backup. A file without it is not restored.
    public static let formatIdentifier = "net.fnxlabs.cupo.backup"
    /// The version this build writes and the newest it reads.
    public static let currentVersion = 1

    public var format: String
    public var version: Int
    public var exportedAt: Date
    public var accounts: [AgentAccount]
    public var settings: AppSettings

    public init(accounts: [AgentAccount], settings: AppSettings, exportedAt: Date) {
        format = Self.formatIdentifier
        version = Self.currentVersion
        self.exportedAt = exportedAt
        self.accounts = accounts
        self.settings = settings
    }
}

/// What can stop a backup from being read or restored.
public enum BackupError: LocalizedError, Equatable {
    case notACupoBackup
    case unsupportedVersion(Int)
    case duplicateAccountIDs
    case restoreUnavailable
    case currentDataUnreadable
    case restoreNotSaved
    case tooLarge

    public var errorDescription: String? {
        switch self {
        case .notACupoBackup:
            return String(localized: "This file is not a Cupo backup.")
        case .unsupportedVersion(let version):
            return String(localized: "This backup was written by a newer version of Cupo (format \(version)).")
        case .duplicateAccountIDs:
            return String(localized: "This backup contains two agents with the same identifier.")
        case .restoreUnavailable:
            return String(localized: "Cupo cannot restore a backup while another copy is using its data folder.")
        case .currentDataUnreadable:
            return String(localized: "Cupo could not read the agents or settings the backup would replace. Restart Cupo and try again.")
        case .restoreNotSaved:
            return String(localized: "Cupo could not save the restored agents and settings, so nothing was changed.")
        case .tooLarge:
            return String(localized: "This file is too large to be a Cupo backup.")
        }
    }
}

/// Reads and writes `CupoBackup` documents. Encoding is stable and readable, with dates in ISO 8601, so a backup can be
/// inspected in a text editor without losing anything.
public enum BackupDocument {
    /// The largest file that can be a Cupo backup. A real backup is a few kilobytes for each agent; a file past this size
    /// is refused before it is parsed, so a wrong choice in the open panel cannot exhaust memory.
    public static let maximumBytes = 25 * 1024 * 1024

    /// The JSON for `accounts` and `settings`, exported at `exportedAt`.
    public static func encode(accounts: [AgentAccount], settings: AppSettings, exportedAt: Date) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(CupoBackup(accounts: accounts, settings: settings, exportedAt: exportedAt))
    }

    /// The backup held in `data`. A file that is too large, a foreign file, a version this build does not know, and
    /// duplicate agent identifiers are refused before anything is restored.
    public static func decode(_ data: Data) throws -> CupoBackup {
        guard data.count <= maximumBytes else { throw BackupError.tooLarge }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // Read the marker and the version before the whole document. A newer backup may name a provider or a setting this
        // build cannot decode; it must still be reported as a newer backup, not as a file that is not a Cupo backup.
        guard let header = try? decoder.decode(Header.self, from: data),
              header.format == CupoBackup.formatIdentifier,
              let version = header.version else {
            throw BackupError.notACupoBackup
        }
        guard version >= 1, version <= CupoBackup.currentVersion else {
            throw BackupError.unsupportedVersion(version)
        }
        guard let backup = try? decoder.decode(CupoBackup.self, from: data) else {
            throw BackupError.notACupoBackup
        }
        guard Set(backup.accounts.map(\.id)).count == backup.accounts.count else {
            throw BackupError.duplicateAccountIDs
        }
        return backup
    }

    /// Only the two fields that identify the document and decide whether this build can read it.
    private struct Header: Decodable {
        let format: String?
        let version: Int?
    }

    /// "Cupo Backup 2026-10-19.json": the name a save panel starts with.
    public static func suggestedFilename(at date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let day = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        return "Cupo Backup \(day).json"
    }
}

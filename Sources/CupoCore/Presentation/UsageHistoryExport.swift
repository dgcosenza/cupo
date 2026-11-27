import Foundation

/// Why a usage-history export could not be made.
public enum UsageHistoryExportError: LocalizedError, Equatable, Sendable {
    /// The histories of these agents could not be read, so an export would have been incomplete.
    case unreadableAgents([String])

    public var errorDescription: String? {
        switch self {
        case .unreadableAgents(let names):
            let list = names.joined(separator: ", ")
            return String(localized: "Cupo could not read the usage history of \(list). The export was not written.")
        }
    }
}

/// The CSV form of the stored usage history: one row per sample, with the agent, the window and the instant. It is the
/// history Cupo already keeps for its charts, written so a spreadsheet can open it.
public enum UsageHistoryExport {
    /// One history sample under the names the user knows.
    public struct Row: Sendable, Equatable {
        public var accountName: String
        public var provider: ProviderKind
        public var windowTitle: String
        public var windowID: String
        public var usedFraction: Double
        public var timestamp: Date
        public var resetsAt: Date?

        public init(accountName: String, provider: ProviderKind, windowTitle: String, windowID: String,
                    usedFraction: Double, timestamp: Date, resetsAt: Date?) {
            self.accountName = accountName
            self.provider = provider
            self.windowTitle = windowTitle
            self.windowID = windowID
            self.usedFraction = usedFraction
            self.timestamp = timestamp
            self.resetsAt = resetsAt
        }
    }

    /// The header line, always written even when there is no sample.
    public static let header = "Agent,Provider,Window,Window ID,Used %,Timestamp,Resets At"

    /// Every sample of every account, in the order of `accounts`, then by time and window. A window whose title is not in
    /// `windowTitles` is named by its identifier, so a sample never loses which window it belongs to.
    public static func rows(accounts: [AgentAccount], points: [UUID: [HistoryPoint]],
                            windowTitles: [UUID: [String: String]] = [:]) -> [Row] {
        var result: [Row] = []
        for account in accounts {
            var accountRows: [Row] = []
            for point in points[account.id] ?? [] {
                let row = Row(
                    accountName: account.name,
                    provider: account.provider,
                    windowTitle: windowTitles[account.id]?[point.windowID] ?? point.windowID,
                    windowID: point.windowID,
                    usedFraction: point.usedFraction,
                    timestamp: point.timestamp,
                    resetsAt: point.resetsAt
                )
                accountRows.append(row)
            }
            accountRows.sort { lhs, rhs in
                if lhs.timestamp != rhs.timestamp { return lhs.timestamp < rhs.timestamp }
                return lhs.windowID < rhs.windowID
            }
            result.append(contentsOf: accountRows)
        }
        return result
    }

    /// The whole document, with a header and one line per row, ending in a newline.
    public static func csv(rows: [Row]) -> String {
        let lines = [header] + rows.map { row in
            [
                escape(row.accountName),
                escape(row.provider.rawValue),
                escape(row.windowTitle),
                escape(row.windowID),
                percent(row.usedFraction),
                row.timestamp.ISO8601Format(),
                row.resetsAt?.ISO8601Format() ?? "",
            ].joined(separator: ",")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The whole document for the given accounts.
    public static func csv(accounts: [AgentAccount], points: [UUID: [HistoryPoint]],
                           windowTitles: [UUID: [String: String]] = [:]) -> String {
        csv(rows: rows(accounts: accounts, points: points, windowTitles: windowTitles))
    }

    /// The share used as a number with a dot and two decimals, whatever the system locale, so a spreadsheet reads it as a
    /// number rather than as text.
    static func percent(_ fraction: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), fraction * 100)
    }

    /// A CSV field: quoted only when it contains a comma, a quote or a line break, with inner quotes doubled. A field
    /// that begins with a character a spreadsheet may read as the start of a formula is prefixed with an apostrophe, so
    /// an agent name can never become a formula.
    static func escape(_ field: String) -> String {
        let safe = neutralize(field)
        guard safe.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return safe }
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// `field` with a leading apostrophe when its first character could start a formula in a spreadsheet (`=`, `+`, `-`,
    /// `@`, tab or carriage return). Plain text is returned unchanged.
    static func neutralize(_ field: String) -> String {
        guard let first = field.first, "=+-@\t\r".contains(first) else { return field }
        return "'" + field
    }
}

import Foundation
import CupoCore

/// Reads the usage in OpenCode's database through the system's `sqlite3` tool, which opens the file read-only.
/// Cupo never opens the database file itself.
enum OpenCodeDatabase {
    /// The tool that reads the database.
    static let sqlite = URL(fileURLWithPath: "/usr/bin/sqlite3")
    /// The time limit of one query, in seconds.
    static let timeout: TimeInterval = 20

    /// The totals of `database` in the periods of `periods`. The current statement is tried first, and the legacy
    /// statement when it fails, which is how a database without `session_message` is read. Throws `ProviderError` when
    /// the tool cannot run, does not finish in time, fails, or answers something that is not the usage row, and
    /// `CancellationError` when the task was cancelled.
    static func totals(at database: URL, periods: OpenCodePeriods, in environment: ProviderEnvironment) async throws -> OpenCodeTotals {
        let current = try await run(OpenCodeQuery.sql(for: periods), at: database, in: environment)
        if current.exitCode == 0 {
            return try OpenCodeTotals.read(sqliteOutput: current.stdout)
        }
        let legacy = try await run(OpenCodeQuery.legacySQL(for: periods), at: database, in: environment)
        guard legacy.exitCode == 0 else {
            throw ProviderError.invalidResponse(OpenCodeMessages.databaseUnreadable)
        }
        return try OpenCodeTotals.read(sqliteOutput: legacy.stdout)
    }

    /// One run of the tool over one statement. A failure the runner names is passed on, and any other error is read as
    /// an unreadable database. A non-zero exit code is returned, not thrown, so the caller can retry.
    private static func run(_ sql: String, at database: URL, in environment: ProviderEnvironment) async throws -> ProcessOutput {
        do {
            return try await environment.processes.run(
                executable: sqlite,
                arguments: ["-readonly", "-json", "-cmd", ".timeout 2000", database.path, sql],
                stdin: nil,
                timeout: timeout
            )
        } catch let error as ProviderError {
            throw error
        } catch let error as CancellationError {
            throw error
        } catch {
            // Any other error from the runner is not a failure the provider contract names, so it is read as an unreadable database.
            throw ProviderError.invalidResponse(OpenCodeMessages.databaseUnreadable)
        }
    }
}

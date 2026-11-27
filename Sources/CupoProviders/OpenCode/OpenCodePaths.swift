import Foundation
import CupoCore

/// The places OpenCode keeps its files, and the default of each path that an account may override.
enum OpenCodePaths {
    /// OpenCode's database for `account`: its `databasePath` setting when one is set, else the default location.
    static func database(for account: AgentAccount, in environment: ProviderEnvironment) -> URL {
        guard let override = account.setting(ProviderSettingKey.databasePath) else {
            return defaultDatabase(in: environment)
        }
        return environment.expandingTilde(override)
    }

    /// OpenCode's database in its default location, `~/.local/share/opencode/opencode.db`.
    static func defaultDatabase(in environment: ProviderEnvironment) -> URL {
        environment.home(".local", "share", "opencode", "opencode.db")
    }

    /// OpenCode's log for `account`: the `opencode.log` of the `log` folder next to the database it reads,
    /// `~/.local/share/opencode/log/opencode.log` by default.
    static func log(for account: AgentAccount, in environment: ProviderEnvironment) -> URL {
        database(for: account, in: environment)
            .deletingLastPathComponent()
            .appendingPathComponent("log", isDirectory: true)
            .appendingPathComponent("opencode.log")
    }

    /// The file of provider keys that OpenCode is run with, `~/.config/opencode/keys.env` by default.
    static func defaultKeysFile(in environment: ProviderEnvironment) -> URL {
        environment.home(".config", "opencode", "keys.env")
    }

    /// OpenCode's own saved sign-ins, `~/.local/share/opencode/auth.json`.
    static func authFile(in environment: ProviderEnvironment) -> URL {
        environment.home(".local", "share", "opencode", "auth.json")
    }
}

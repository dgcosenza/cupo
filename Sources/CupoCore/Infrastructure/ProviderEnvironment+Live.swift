import Foundation

public extension ProviderEnvironment {
    /// The app’s environment: real HTTP, files, keychain and processes, the system clock, and by default the real home directory.
    /// The tools it starts are confined for that same home directory.
    /// - Parameter homeDirectory: The home directory providers resolve `~` against. Tests pass their own.
    static func live(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> ProviderEnvironment {
        let processes = LiveProcessRunner(home: homeDirectory)
        return ProviderEnvironment(
            http: LiveHTTPClient(),
            files: LiveFileAccess(),
            keychain: LiveKeychainAccess(processes: processes),
            processes: processes,
            homeDirectory: homeDirectory,
            environmentVariables: ProcessInfo.processInfo.environment
        )
    }
}

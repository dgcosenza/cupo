import Foundation
import CupoCore

/// The environment of demo mode. Every capability refuses or answers "nothing", so a demo provider cannot reach the
/// network, the keychain, the user’s files or a command-line tool, even if one were registered by mistake.
enum DemoEnvironment {
    /// A provider environment with a live clock and no access to anything outside the app.
    static func make() -> ProviderEnvironment {
        ProviderEnvironment(
            http: RefusingHTTPClient(),
            files: EmptyFileAccess(),
            keychain: EmptyKeychain(),
            processes: RefusingProcessRunner(),
            homeDirectory: FileManager.default.temporaryDirectory
        )
    }
}

/// Makes no request: every call fails the way an offline network does.
struct RefusingHTTPClient: HTTPClient {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        throw ProviderError.network(String(localized: "Demo mode makes no network requests."))
    }
}

/// Sees no files: nothing exists and nothing can be read.
struct EmptyFileAccess: FileAccess {
    func contents(of url: URL) throws -> Data {
        throw CocoaError(.fileReadNoSuchFile)
    }

    func fileExists(at url: URL) -> Bool {
        false
    }

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        throw CocoaError(.fileReadNoSuchFile)
    }

    func modificationDate(of url: URL) -> Date? {
        nil
    }

    func resolvingSymlinks(in url: URL) -> URL {
        url
    }
}

/// Holds no secrets: every keychain item is absent.
struct EmptyKeychain: KeychainAccess {
    func genericPassword(service: String, account: String?) async throws -> Data? {
        nil
    }
}

/// Runs nothing: no tool is found and no process can start.
struct RefusingProcessRunner: ProcessRunner {
    func locate(_ tool: String) -> URL? {
        nil
    }

    func run(executable: URL, arguments: [String], stdin: Data?, timeout: TimeInterval) async throws -> ProcessOutput {
        throw ProviderError.unavailable(String(localized: "Demo mode runs no command-line tools."))
    }

    func converse(
        executable: URL,
        arguments: [String],
        stdinLines: [String],
        timeout: TimeInterval,
        isComplete: @escaping @Sendable (String) -> Bool
    ) async throws -> [String] {
        throw ProviderError.unavailable(String(localized: "Demo mode runs no command-line tools."))
    }
}

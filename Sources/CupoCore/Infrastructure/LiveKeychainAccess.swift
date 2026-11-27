import Foundation

/// A keychain that can also say whether an item exists without reading its secret. Detection uses this, so that a
/// sign-in’s tokens are not moved into memory just to answer yes or no.
public protocol KeychainPresenceChecking: KeychainAccess {
    /// `true` when a generic-password item matches. Throws `ProviderError.needsAuthentication` when the answer cannot be given.
    func hasGenericPassword(service: String, account: String?) async throws -> Bool
}

/// `KeychainAccess` that reads generic-password items through `/usr/bin/security`.
///
/// The `security` tool is used instead of `SecItemCopyMatching`: its keychain access list already trusts it,
/// so Cupo does not trigger a prompt after every rebuild. Any failure, including a timeout caused by an
/// unanswered keychain prompt, is reported as `needsAuthentication`.
public struct LiveKeychainAccess: KeychainPresenceChecking {
    private static let securityTool = URL(fileURLWithPath: "/usr/bin/security")
    /// `errSecItemNotFound`, the exit status of `security` when no item matches.
    private static let notFoundStatus: Int32 = 44
    private static let timeout: TimeInterval = 10

    private let processes: any ProcessRunner

    /// - Parameter processes: The runner used to start `security`. Tests pass a fake.
    public init(processes: any ProcessRunner = LiveProcessRunner()) {
        self.processes = processes
    }

    /// The secret of a generic-password item, or `nil` when no such item exists.
    /// Throws `ProviderError.needsAuthentication` when the item exists but cannot be read.
    public func genericPassword(service: String, account: String?) async throws -> Data? {
        guard let output = try await lookup(service: service, account: account, revealSecret: true) else {
            return nil
        }
        // `-w` prints the secret followed by one newline; the newline is not part of the secret.
        var secret = output.stdout
        if secret.last == UInt8(ascii: "\n") {
            secret.removeLast()
        }
        return secret
    }

    /// `true` when a matching item exists. The secret is never requested, so `security` prints only the item’s
    /// attributes, which Cupo discards; the exit status alone answers.
    public func hasGenericPassword(service: String, account: String?) async throws -> Bool {
        try await lookup(service: service, account: account, revealSecret: false) != nil
    }

    /// Runs the lookup. `nil` when no item matches; the output of a successful lookup otherwise.
    private func lookup(service: String, account: String?, revealSecret: Bool) async throws -> ProcessOutput? {
        var arguments = ["find-generic-password", "-s", service]
        if let account {
            arguments += ["-a", account]
        }
        if revealSecret {
            arguments.append("-w")
        }

        let output: ProcessOutput
        do {
            output = try await processes.run(
                executable: Self.securityTool,
                arguments: arguments,
                stdin: nil,
                timeout: Self.timeout
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ProviderError.needsAuthentication(Self.unreadableMessage)
        }

        switch output.exitCode {
        case 0:
            return output
        case Self.notFoundStatus:
            return nil
        default:
            throw ProviderError.needsAuthentication(Self.unreadableMessage)
        }
    }

    private static var unreadableMessage: String {
        String(localized: "The keychain item could not be read. Unlock your keychain and try again.")
    }
}

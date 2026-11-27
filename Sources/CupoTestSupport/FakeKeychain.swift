import Foundation
import CupoCore

/// `KeychainAccess` that serves items stored with `setItem`.
///
/// A lookup with an account matches only the item stored with that account. A lookup with `account == nil`
/// matches the first item of the service, whatever its account. Every lookup is counted, including lookups
/// that throw. A presence check is a lookup too; `secretReadCount` counts only the reads that return the secret.
/// Invariant: `items`, `storedError` and both counters are accessed only under `lock`.
public final class FakeKeychain: KeychainPresenceChecking, @unchecked Sendable {
    private struct Item {
        let service: String
        let account: String?
        let secret: String
    }

    private let lock = NSLock()
    private var items: [Item] = []
    private var storedError: ProviderError?
    private var lookups = 0
    private var secretReads = 0

    /// Creates an empty keychain.
    public init() {}

    /// Stores the item identified by `service` and `account`, replacing an existing item with the same identity.
    public func setItem(service: String, account: String? = nil, secret: String) {
        lock.withLock {
            items.removeAll { $0.service == service && $0.account == account }
            items.append(Item(service: service, account: account, secret: secret))
        }
    }

    /// When set, every lookup throws this error instead of answering.
    public var error: ProviderError? {
        get { lock.withLock { storedError } }
        set { lock.withLock { storedError = newValue } }
    }

    /// The number of lookups made so far, including presence checks and lookups that threw.
    public var lookupCount: Int {
        lock.withLock { lookups }
    }

    /// The number of lookups that returned or could have returned a secret, which is every `genericPassword` call.
    public var secretReadCount: Int {
        lock.withLock { secretReads }
    }

    /// Returns the secret of the matching item as UTF-8, or `nil` when no item matches. Throws `error` when it is set.
    public func genericPassword(service: String, account: String?) async throws -> Data? {
        try lock.withLock {
            lookups += 1
            secretReads += 1
            if let storedError {
                throw storedError
            }
            let match = items.first { $0.service == service && (account == nil || $0.account == account) }
            return match.map { Data($0.secret.utf8) }
        }
    }

    /// `true` when a matching item exists, without returning its secret. Throws `error` when it is set.
    public func hasGenericPassword(service: String, account: String?) async throws -> Bool {
        try lock.withLock {
            lookups += 1
            if let storedError {
                throw storedError
            }
            return items.contains { $0.service == service && (account == nil || $0.account == account) }
        }
    }
}

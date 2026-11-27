import Foundation

/// Serializes the CLI renewals that write one credential file.
///
/// Claude Code, Grok Build and Codex renew a rotating sign-in by running their own CLI, which writes the new refresh
/// token to disk. Two renewals of the same credential at once can make the second CLI read a token the first has
/// already replaced, signing the person out. A refresh, a connection check and a restore can otherwise overlap, so
/// every such renewal waits here for the previous one on the same credential.
actor CredentialRenewalGate {
    static let shared = CredentialRenewalGate()

    private var locked: Set<String> = []
    private var waiters: [String: [CheckedContinuation<Void, Never>]] = [:]

    /// Runs `body` after the previous body for `key` has finished, and releases the key when it returns or throws.
    func withLock<T: Sendable>(_ key: String, _ body: @Sendable () async throws -> T) async rethrows -> T {
        await acquire(key)
        defer { release(key) }
        return try await body()
    }

    private func acquire(_ key: String) async {
        guard locked.contains(key) else {
            locked.insert(key)
            return
        }
        await withCheckedContinuation { continuation in
            waiters[key, default: []].append(continuation)
        }
    }

    private func release(_ key: String) {
        guard var queue = waiters[key], !queue.isEmpty else {
            locked.remove(key)
            return
        }
        let next = queue.removeFirst()
        waiters[key] = queue.isEmpty ? nil : queue
        next.resume()
    }
}

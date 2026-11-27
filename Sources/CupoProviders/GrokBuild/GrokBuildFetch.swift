import Foundation
import CupoCore

/// The fetch flow: read the session, renew it when needed, send the billing request and map its answer.
enum GrokBuildFetch {
    /// The account’s reading. Throws `ProviderError`, or `CancellationError` when the calling task was cancelled.
    static func fetch(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        let home = GrokBuildCredentials.homeDirectory(for: account, in: environment)
        let answer = try await billingAnswer(for: account, home: home, in: environment)
        let root = try billingDocument(from: answer.response)
        return try GrokBuildUsageMapper.reading(
            from: root,
            planName: GrokBuildPlanReader.planName(home: home, files: environment.files),
            accountLabel: answer.session.email
        )
    }

    /// The first answer that is not `401`, with the session that produced it.
    ///
    /// The session is renewed before the request when it has expired, and after a `401`, but at most once per fetch.
    /// A `401` is always followed by one retry, so a second `401` reports that the session was rejected.
    private static func billingAnswer(
        for account: AgentAccount,
        home: URL,
        in environment: ProviderEnvironment
    ) async throws -> (response: HTTPResponse, session: GrokBuildSession) {
        var session = try GrokBuildCredentials.readSession(home: home, in: environment)
        var renewed = false
        if GrokBuildCredentials.isExpired(session, at: environment.now()) {
            session = try await GrokBuildRenewal.renew(account: account, home: home, in: environment)
            renewed = true
        }
        var response = try await send(session, in: environment)
        guard response.status == 401 else {
            return (response, session)
        }
        if !renewed {
            session = try await GrokBuildRenewal.renew(account: account, home: home, in: environment)
        }
        response = try await send(session, in: environment)
        guard response.status == 401 else {
            return (response, session)
        }
        throw ProviderError.needsAuthentication(GrokBuildMessage.sessionRejected)
    }

    /// Sends the billing request with the session’s key. A `ProviderError` passes through unchanged, and any other
    /// error from the transport becomes a network failure, so the caller never sees a foreign error type.
    private static func send(_ session: GrokBuildSession, in environment: ProviderEnvironment) async throws -> HTTPResponse {
        do {
            return try await environment.http.send(GrokBuildRequest.billing(key: session.key, in: environment))
        } catch let error as ProviderError {
            throw error
        } catch let error as CancellationError {
            throw error
        } catch {
            throw ProviderError.network(GrokBuildMessage.connectionFailed)
        }
    }

    /// Maps the status of a billing answer, and parses the body of a `200`.
    private static func billingDocument(from response: HTTPResponse) throws -> JSONValue {
        switch response.status {
        case 200:
            do {
                return try JSONValue.parse(response.body)
            } catch {
                throw ProviderError.invalidResponse(GrokBuildMessage.unreadable)
            }
        case 401:
            throw ProviderError.needsAuthentication(GrokBuildMessage.sessionRejected)
        case 403:
            throw ProviderError.unavailable(GrokBuildMessage.noUsage)
        case 429:
            throw ProviderError.rateLimited(retryAfter: retryDelay(response.retryAfter))
        case 500...599:
            throw ProviderError.network(GrokBuildMessage.temporarilyUnavailable)
        default:
            throw ProviderError.invalidResponse(GrokBuildMessage.unexpectedStatus(response.status))
        }
    }

    /// The `Retry-After` delay, or `nil` when it cannot be shown. The error sentence rounds the delay to an `Int`, which traps for
    /// infinity, NaN and values beyond the range of `Int`, so such a header is treated as absent rather than passed on.
    private static func retryDelay(_ seconds: TimeInterval?) -> TimeInterval? {
        guard let seconds, Int(exactly: seconds.rounded()) != nil else { return nil }
        return seconds
    }
}

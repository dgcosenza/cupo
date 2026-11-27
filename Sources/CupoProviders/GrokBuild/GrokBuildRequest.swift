import Foundation
import CupoCore

/// The request Cupo sends for Grok Build: the billing document of one session.
enum GrokBuildRequest {
    /// The only endpoint Cupo calls for Grok Build. The URL is a literal, so it cannot fail to parse.
    static let billingURL = URL(string: "https://cli-chat-proxy.grok.com/v1/billing?format=credits")!

    /// A `GET` of the billing document, authorised with the bearer key of one session.
    static func billing(key: String, in environment: ProviderEnvironment) -> HTTPRequest {
        HTTPRequest(
            method: "GET",
            url: billingURL,
            headers: [
                "Authorization": "Bearer \(key)",
                "Accept": "application/json",
                "User-Agent": environment.userAgent,
            ]
        )
    }
}

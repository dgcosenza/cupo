import Foundation

/// The sanitized captures from `docs/fixtures/`, embedded verbatim, and builders for variants of them.
enum GrokBuildFixtures {
    /// `grok-auth.json`: one sign-in entry, expiring 2026-10-11T21:54:33Z, which is after `TestEnvironment.referenceNow`.
    static let auth = #"""
        {"https://auth.x.ai::00000000-aaaa-bbbb-cccc-000000000000":{"key":"FAKE-GROK-SESSION-KEY","auth_mode":"oidc","create_time":"2026-10-11T15:54:33.889800Z","user_id":"11111111-2222-3333-4444-555555555555","email":"person@example.com","first_name":"Person","principal_type":"User","principal_id":"11111111-2222-3333-4444-555555555555","team_id":"66666666-7777-8888-9999-000000000000","coding_data_retention_opt_out":true,"refresh_token":"FAKE-GROK-REFRESH-TOKEN","expires_at":"2026-10-11T21:54:33.889800Z","oidc_issuer":"https://auth.x.ai","oidc_client_id":"00000000-aaaa-bbbb-cccc-000000000000"}}
        """#

    /// `grok-billing.json`: a fully used weekly period with two products that have a share and two that have none.
    static let billing = #"""
        {"config":{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-10-06T21:42:39.813999+00:00","end":"2026-10-13T21:42:39.813999+00:00"},"creditUsagePercent":100.0,"onDemandCap":{"val":0},"onDemandUsed":{"val":0},"productUsage":[{"product":"GrokBuild","usagePercent":98.0},{"product":"GrokTasks","usagePercent":2.0},{"product":"GrokChat"},{"product":"GrokImagine"}],"isUnifiedBillingUser":true,"prepaidBalance":{"val":0},"topUpMethod":"TOP_UP_METHOD_SAVED_PAYMENT_METHOD","billingPeriodStart":"2026-10-06T21:42:39.813999+00:00","billingPeriodEnd":"2026-10-13T21:42:39.813999+00:00"}}
        """#

    /// `grok-billing-partial.json`: 47% of the weekly period used, with one product that has no share.
    static let billingPartial = #"""
        {"config":{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-10-06T21:42:39.813999+00:00","end":"2026-10-13T21:42:39.813999+00:00"},"creditUsagePercent":47.0,"onDemandCap":{"val":0},"onDemandUsed":{"val":0},"productUsage":[{"product":"GrokBuild","usagePercent":100.0},{"product":"GrokChat"}],"isUnifiedBillingUser":true,"prepaidBalance":{"val":0}}}
        """#

    /// `grok-settings-cache.json`: the settings payload is a string that itself holds JSON. Its tier is `SuperGrok`.
    static let settingsCache = #"""
        {"payload":"{\"fetched_at\":\"2026-10-11T07:22:47.295524Z\",\"grok_version\":\"1.0.50\",\"origin\":\"https://cli-chat-proxy.grok.com/v1\",\"client\":\"grok-shell\",\"settings\":{\"release_channel\":\"stable\",\"default_model\":\"grok-4.7\",\"subscription_tier\":null,\"subscription_tier_display\":\"SuperGrok\",\"allow_access\":true}}","signature":[2,226,218,73]}
        """#

    /// The access token of the fixture session. Must never appear in a request other than the billing request, nor in any error.
    static let sessionKey = "FAKE-GROK-SESSION-KEY"
    /// The refresh token of the fixture session. Cupo never reads or sends it.
    static let refreshToken = "FAKE-GROK-REFRESH-TOKEN"
    /// The key that the simulated CLI writes when it renews the session.
    static let renewedKey = "FAKE-GROK-RENEWED-KEY"

    /// `2026-10-13T21:42:39.813999Z`: the end of the fixture billing period, which is the reset instant.
    static let periodEnd = Date(timeIntervalSince1970: 1_791_927_759.813999)
    /// `2026-10-06T21:42:39.813999Z`: the start of the fixture billing period.
    static let periodStart = Date(timeIntervalSince1970: 1_791_322_959.813999)

    /// An `auth.json` with one sign-in entry, in the shape the CLI writes.
    static func auth(key: String, expiresAt: String, email: String = "person@example.com") -> String {
        #"{"https://auth.x.ai::00000000-aaaa-bbbb-cccc-000000000000":{"key":"\#(key)","email":"\#(email)","expires_at":"\#(expiresAt)","refresh_token":"FAKE-GROK-REFRESH-TOKEN"}}"#
    }
}

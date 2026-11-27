/// Fixtures from docs/fixtures, embedded verbatim. Every token, key and identifier in them is obviously fake.
enum CodexFixtures {
    /// codex-auth.json: a ChatGPT sign-in with an access token, a refresh token and an identity token.
    static let authChatGPT = #"""
{"auth_mode":"chatgpt","OPENAI_API_KEY":null,"tokens":{"id_token":"FAKE-ID-TOKEN","access_token":"FAKE-CODEX-ACCESS-TOKEN","refresh_token":"FAKE-CODEX-REFRESH-TOKEN","account_id":"00000000-1111-2222-3333-444444444444"},"last_refresh":"2026-10-09T17:00:35.500543Z"}
"""#

    /// codex-auth-apikey.json: an API-key sign-in with no ChatGPT tokens.
    static let authAPIKey = #"""
{"auth_mode":"apikey","OPENAI_API_KEY":"FAKE-OPENAI-API-KEY","tokens":null,"last_refresh":null}
"""#

    /// codex-wham-usage.json: the usage endpoint’s answer for a Plus plan.
    static let usage = #"""
{"user_id":"user-FAKE","account_id":"00000000-1111-2222-3333-444444444444","email":"person@example.com","plan_type":"plus","rate_limit":{"allowed":true,"limit_reached":false,"primary_window":{"used_percent":22,"limit_window_seconds":18000,"reset_after_seconds":17086,"reset_at":1791751107},"secondary_window":{"used_percent":11,"limit_window_seconds":604800,"reset_after_seconds":561845,"reset_at":1792295866}},"code_review_rate_limit":null,"additional_rate_limits":null,"model_usage":{"gpt-6-astra":{"available":true,"available_at":null,"credits_would_enable":false}},"credits":{"has_credits":false,"unlimited":false,"overage_limit_reached":false,"balance":"0","approx_local_messages":[0,0],"approx_cloud_messages":[0,0]},"spend_control":{"reached":false,"individual_limit":null},"rate_limit_reached_type":null,"promo":null,"rate_limit_reset_credits":{"available_count":2,"applicable_available_count":0}}
"""#

    /// codex-appserver.jsonl: the CLI’s answers to the three requests, one JSON message per line.
    static let appServerJSONL = #"""
{"id":0,"result":{"userAgent":"Cupo/0.162.1 (Mac OS 27.0.1; arm64) unknown (Cupo; 1.0)","codexHome":"/Users/someone/.codex","platformFamily":"unix","platformOs":"macos"}}
{"method":"remoteControl/status/changed","params":{"status":"disabled","serverName":"host","installationId":"00000000-0000-0000-0000-000000000000","environmentId":null},"emittedAtMs":1791734026276}
{"method":"account/updated","params":{"authMode":"chatgpt","planType":"plus"},"emittedAtMs":1791734026710}
{"id":1,"result":{"ordinaryUsageAllowed":true,"rateLimits":{"limitId":"codex","limitName":null,"normalModelSlug":null,"primary":{"usedPercent":22,"windowDurationMins":300,"resetsAt":1791751107},"secondary":{"usedPercent":11,"windowDurationMins":10080,"resetsAt":1792295866},"credits":{"hasCredits":false,"unlimited":false,"balance":"0"},"individualLimit":null,"spendControlReached":false,"planType":"plus","rateLimitReachedType":null},"rateLimitsByLimitId":{"codex":{"limitId":"codex","limitName":null,"normalModelSlug":null,"primary":{"usedPercent":22,"windowDurationMins":300,"resetsAt":1791751107},"secondary":{"usedPercent":11,"windowDurationMins":10080,"resetsAt":1792295866},"credits":{"hasCredits":false,"unlimited":false,"balance":"0"},"individualLimit":null,"spendControlReached":false,"planType":"plus","rateLimitReachedType":null}},"rateLimitResetCredits":{"availableCount":2,"credits":[{"id":"RateLimitResetCredit_FAKE1","resetType":"codexRateLimits","status":"available","grantedAt":1790701159,"expiresAt":1793293159,"title":"Full reset (Weekly + 5 hr)","description":"Thanks for using Codex! You've been granted one free rate limit reset."}]},"accountId":"00000000-1111-2222-3333-444444444444","rateLimitUpsell":null}}
"""#

    /// `appServerJSONL` split into its lines.
    static var appServerLines: [String] {
        appServerJSONL.split(separator: "\n").map(String.init)
    }
}

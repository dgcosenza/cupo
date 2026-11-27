// Claude Code responses and keychain secret, copied verbatim from docs/fixtures.
// Every token and identifier in them is fake.

enum ClaudeCodeFixtures {
    /// docs/fixtures/claude-keychain.json: the sign-in Claude Code keeps in the keychain.
    static let keychainSecret = #"""
{"claudeAiOauth":{"accessToken":"FAKE-CLAUDE-ACCESS-TOKEN","refreshToken":"FAKE-CLAUDE-REFRESH-TOKEN","expiresAt":1791762238157,"refreshTokenExpiresAt":1793151955157,"scopes":["user:file_upload","user:inference","user:mcp_servers","user:plugins","user:profile","user:sessions:claude_code"],"subscriptionType":"pro","rateLimitTier":"default_claude_ai"}}
"""#

    /// docs/fixtures/claude-usage.json: a Pro account with extra usage disabled and many unrelated keys.
    static let usageMain = #"""
{"five_hour":{"utilization":3.0,"resets_at":"2026-10-11T20:49:59.918614+00:00","limit_dollars":null,"used_dollars":null,"remaining_dollars":null,"locked_reason":null},"seven_day":{"utilization":0.0,"resets_at":"2026-10-18T07:59:59.918643+00:00","limit_dollars":null,"used_dollars":null,"remaining_dollars":null,"locked_reason":null},"seven_day_oauth_apps":null,"seven_day_opus":null,"seven_day_sonnet":null,"seven_day_cowork":null,"seven_day_omelette":null,"tangelo":null,"iguana_necktie":{"utilization":100.0,"resets_at":"2026-11-05T07:59:00+00:00","limit_dollars":100,"used_dollars":100.119748,"remaining_dollars":0.0,"locked_reason":null},"omelette_promotional":null,"extra_usage":{"is_enabled":false,"monthly_limit":null,"used_credits":null,"utilization":null,"currency":null,"decimal_places":null,"disabled_reason":null,"user_disabled":true,"spend_limit_reached":false,"credits_ever_enabled":true,"daily":null,"weekly":null},"limits":[{"kind":"session","group":"session","percent":3,"severity":"normal","resets_at":"2026-10-11T20:49:59.918614+00:00","scope":null,"is_active":true},{"kind":"weekly_all","group":"weekly","percent":0,"severity":"normal","resets_at":"2026-10-18T07:59:59.918643+00:00","scope":null,"is_active":false}],"spend":{"used":{"amount_minor":0,"currency":"USD","exponent":2},"limit":null,"percent":0,"severity":"normal","enabled":false,"disabled_reason":null,"cap":null,"balance":null,"auto_reload":null,"can_purchase_credits":false,"can_toggle":false},"member_dashboard_available":false,"seven_day_breakdown":null,"weekly_scoped_shares":null}
"""#

    /// docs/fixtures/claude-usage-max-plan.json: Opus and Sonnet weekly windows and enabled extra usage.
    static let usageMaxPlan = #"""
{"five_hour":{"utilization":62.5,"resets_at":"2026-10-11T20:49:59.918614+00:00"},"seven_day":{"utilization":41.0,"resets_at":"2026-10-18T07:59:59.918643+00:00"},"seven_day_opus":{"utilization":88.0,"resets_at":"2026-10-18T07:59:59.918643+00:00"},"seven_day_sonnet":{"utilization":12.0,"resets_at":"2026-10-18T07:59:59.918643+00:00"},"seven_day_oauth_apps":null,"extra_usage":{"is_enabled":true,"monthly_limit":5000,"used_credits":1250,"utilization":25.0,"currency":"USD"}}
"""#

    /// docs/fixtures/claude-usage-idle.json: a five-hour window that has not started yet.
    static let usageIdle = #"""
{"five_hour":{"utilization":0.0,"resets_at":null},"seven_day":{"utilization":17.0,"resets_at":"2026-10-18T07:59:59.918643+00:00"},"seven_day_opus":null,"seven_day_sonnet":null,"limits":[{"kind":"session","group":"session","percent":0,"severity":"normal","resets_at":null,"scope":null,"is_active":false},{"kind":"weekly_all","group":"weekly","percent":17,"severity":"normal","resets_at":"2026-10-18T07:59:59.918643+00:00","scope":null,"is_active":true}]}
"""#

    /// docs/fixtures/claude-usage-limits-only.json: no top-level windows, so the limits array is used.
    static let usageLimitsOnly = #"""
{"limits":[{"kind":"session","group":"session","percent":45,"severity":"normal","resets_at":"2026-10-11T20:49:59.918614+00:00","scope":null,"is_active":true},{"kind":"weekly_all","group":"weekly","percent":71,"severity":"warning","resets_at":"2026-10-18T07:59:59.918643+00:00","scope":null,"is_active":true},{"kind":"weekly_model","group":"weekly","percent":90,"severity":"critical","resets_at":"2026-10-18T07:59:59.918643+00:00","scope":"opus","is_active":true}]}
"""#

    /// docs/fixtures/claudeCode/usage-with-limits-list.json: the provider's own `limits` list (a session and a weekly limit)
    /// next to the named fields, and the weekly usage by product.
    static let usageWithLimitsList = #"""
{
  "five_hour": { "utilization": 13.0, "resets_at": "2026-10-13T01:39:59.677487+00:00", "limit_dollars": null, "used_dollars": null, "remaining_dollars": null, "locked_reason": null },
  "seven_day": { "utilization": 64.0, "resets_at": "2026-10-18T07:59:59.677507+00:00", "limit_dollars": null, "used_dollars": null, "remaining_dollars": null, "locked_reason": null },
  "seven_day_oauth_apps": null,
  "seven_day_opus": null,
  "seven_day_sonnet": null,
  "seven_day_cowork": null,
  "extra_usage": { "is_enabled": false, "monthly_limit": null, "used_credits": null, "utilization": null, "currency": null, "user_disabled": true, "spend_limit_reached": false },
  "limits": [
    { "kind": "session", "group": "session", "percent": 13, "severity": "normal", "resets_at": "2026-10-13T01:39:59.677487+00:00", "scope": null, "is_active": false },
    { "kind": "weekly_all", "group": "weekly", "percent": 64, "severity": "normal", "resets_at": "2026-10-18T07:59:59.677507+00:00", "scope": null, "is_active": true }
  ],
  "seven_day_breakdown": {
    "as_of": "2026-10-12T20:43:53.713874+00:00",
    "window_started_at": "2026-10-11T07:59:59.677507+00:00",
    "rows": [
      { "key": "claude_code", "display_name": "Claude Code", "percent": 100 },
      { "key": "chat", "display_name": "Chats", "percent": 0 },
      { "key": "cowork", "display_name": "Cowork", "percent": 0 },
      { "key": "other", "display_name": "Other", "percent": 0 }
    ]
  }
}
"""#

}

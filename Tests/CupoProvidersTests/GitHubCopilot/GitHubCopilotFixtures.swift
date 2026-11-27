/// Fixtures from docs/fixtures/gitHubCopilot, embedded verbatim. Every identifier and token in them is obviously fake.
enum GitHubCopilotFixtures {
    /// user-free.json: a free sign-in with limited chat and completion allowances and no premium requests.
    static let userFree = #"""
{
  "id": 10000001,
  "login": "octo-example",
  "access_type_sku": "free_limited_copilot",
  "analytics_tracking_id": "00000000000000000000000000000000",
  "assigned_date": "2026-01-15T10:00:00-03:00",
  "can_signup_for_limited": false,
  "chat_enabled": true,
  "cli_enabled": true,
  "copilot_plan": "individual",
  "organization_login_list": [],
  "organization_list": [],
  "enterprise_list": [],
  "endpoints": { "api": "https://api.individual.githubcopilot.com" },
  "quota_snapshots": {
    "chat": {
      "overage_count": 0, "overage_permitted": false, "percent_remaining": 62.5, "quota_id": "chat",
      "quota_remaining": 125.0, "unlimited": false, "timestamp_utc": "2026-10-12T15:51:35.590Z",
      "has_quota": true, "quota_reset_at": 0, "token_based_billing": true, "credits_used": 0,
      "remaining": 125, "entitlement": 200
    },
    "completions": {
      "overage_count": 0, "overage_permitted": false, "percent_remaining": 100.0, "quota_id": "completions",
      "quota_remaining": 2000.0, "unlimited": false, "timestamp_utc": "2026-10-12T15:51:35.590Z",
      "has_quota": true, "quota_reset_at": 0, "token_based_billing": true, "credits_used": 0,
      "remaining": 2000, "entitlement": 2000
    },
    "premium_interactions": {
      "overage_count": 0, "overage_permitted": false, "percent_remaining": 0.0, "quota_id": "premium_interactions",
      "quota_remaining": 0.0, "unlimited": false, "timestamp_utc": "2026-10-12T15:51:35.590Z",
      "has_quota": false, "quota_reset_at": 0, "token_based_billing": true, "credits_used": 0,
      "remaining": 0, "entitlement": 0
    }
  },
  "token_based_billing": true,
  "quota_reset_date": "2026-11-01",
  "quota_reset_date_utc": "2026-11-01T00:00:00.000Z"
}
"""#

    /// user-premium.json: a paid sign-in with unlimited chat and completions and 300 premium requests a month.
    static let userPremium = #"""
{
  "id": 10000002,
  "login": "octo-example",
  "access_type_sku": "plus_monthly_subscriber_quota",
  "analytics_tracking_id": "00000000000000000000000000000000",
  "assigned_date": "2026-03-02T10:00:00-03:00",
  "can_signup_for_limited": false,
  "chat_enabled": true,
  "cli_enabled": true,
  "copilot_plan": "individual",
  "organization_login_list": [],
  "organization_list": [],
  "enterprise_list": [],
  "endpoints": { "api": "https://api.individual.githubcopilot.com" },
  "quota_snapshots": {
    "chat": {
      "overage_count": 0, "overage_permitted": false, "percent_remaining": 100.0, "quota_id": "chat",
      "quota_remaining": 0.0, "unlimited": true, "timestamp_utc": "2026-10-12T15:51:35.590Z",
      "has_quota": true, "quota_reset_at": 0, "token_based_billing": true, "credits_used": 0,
      "remaining": 0, "entitlement": 0
    },
    "completions": {
      "overage_count": 0, "overage_permitted": false, "percent_remaining": 100.0, "quota_id": "completions",
      "quota_remaining": 0.0, "unlimited": true, "timestamp_utc": "2026-10-12T15:51:35.590Z",
      "has_quota": true, "quota_reset_at": 0, "token_based_billing": true, "credits_used": 0,
      "remaining": 0, "entitlement": 0
    },
    "premium_interactions": {
      "overage_count": 0, "overage_permitted": false, "percent_remaining": 70.0, "quota_id": "premium_interactions",
      "quota_remaining": 210.0, "unlimited": false, "timestamp_utc": "2026-10-12T15:51:35.590Z",
      "has_quota": true, "quota_reset_at": 0, "token_based_billing": true, "credits_used": 0,
      "remaining": 210, "entitlement": 300
    }
  },
  "token_based_billing": true,
  "quota_reset_date": "2026-11-01",
  "quota_reset_date_utc": "2026-11-01T00:00:00.000Z"
}
"""#

    /// user-unlimited.json: a business plan whose every allowance is unlimited.
    static let userUnlimited = #"""
{
  "id": 10000003,
  "login": "octo-example",
  "access_type_sku": "business_seat",
  "analytics_tracking_id": "00000000000000000000000000000000",
  "assigned_date": "2026-01-15T10:00:00-03:00",
  "can_signup_for_limited": false,
  "chat_enabled": true,
  "cli_enabled": true,
  "copilot_plan": "business",
  "organization_login_list": ["example-org"],
  "organization_list": [],
  "enterprise_list": [],
  "endpoints": { "api": "https://api.business.githubcopilot.com" },
  "quota_snapshots": {
    "chat": {
      "overage_count": 0, "overage_permitted": false, "percent_remaining": 100.0, "quota_id": "chat",
      "quota_remaining": 0.0, "unlimited": true, "timestamp_utc": "2026-10-12T15:51:35.590Z",
      "has_quota": true, "quota_reset_at": 0, "token_based_billing": true, "credits_used": 0,
      "remaining": 0, "entitlement": 0
    },
    "completions": {
      "overage_count": 0, "overage_permitted": false, "percent_remaining": 100.0, "quota_id": "completions",
      "quota_remaining": 0.0, "unlimited": true, "timestamp_utc": "2026-10-12T15:51:35.590Z",
      "has_quota": true, "quota_reset_at": 0, "token_based_billing": true, "credits_used": 0,
      "remaining": 0, "entitlement": 0
    },
    "premium_interactions": {
      "overage_count": 0, "overage_permitted": false, "percent_remaining": 100.0, "quota_id": "premium_interactions",
      "quota_remaining": 0.0, "unlimited": true, "timestamp_utc": "2026-10-12T15:51:35.590Z",
      "has_quota": true, "quota_reset_at": 0, "token_based_billing": true, "credits_used": 0,
      "remaining": 0, "entitlement": 0
    }
  },
  "token_based_billing": true,
  "quota_reset_date": "2026-11-01",
  "quota_reset_date_utc": "2026-11-01T00:00:00.000Z"
}
"""#

    /// no-access.json: the answer of GitHub to an account that has no Copilot access.
    static let noAccess = #"""
{
  "message": "Not Found",
  "documentation_url": "https://docs.github.com/rest"
}
"""#

    /// gh-auth-token.txt: the output of `gh auth token`, with a fake token and no line after it.
    static let authToken = #"""
FAKE-GITHUB-TOKEN
"""#
}

import Foundation

/// The sanitized OpenCode and OpenRouter responses of `docs/fixtures/`, embedded as raw string literals. Every value is fake.
enum OpenCodeFixtures {
    /// The data of one assistant message, as OpenCode's `message` table stores it (`opencode-message-data.json`).
    static let messageData = #"""
    {"parentID":"msg_FAKE","role":"assistant","mode":"build","agent":"build","path":{"cwd":"/Users/someone/project","root":"/"},"cost":0.0123,"tokens":{"input":1200,"output":340,"reasoning":120,"cache":{"read":56000,"write":0}},"modelID":"nemotron-3-ultra-free","providerID":"opencode","time":{"created":1791703016397,"completed":1791703021397}}
    """#

    /// The data of one assistant message, as a current database's `session_message` table stores it (sanitized).
    static let sessionMessageData = #"""
    {"agent":"build","model":{"id":"deepseek-v4.1-flash-free","providerID":"opencode","variant":"max"},"tokens":{"input":1200,"output":340,"reasoning":120,"cache":{"read":56000,"write":0}},"cost":0.0123,"time":{"created":1791703016397,"streamed":1791703021397}}
    """#

    /// The one row the usage statement returns (`opencode-usage-query.json`). Its `models_week` column arrives as a
    /// string that holds the JSON array, as sqlite3 quotes every text column of its JSON output.
    static let usageRow = #"""
    [{"tokens_5h":1250000,"input_5h":210000,"output_5h":40000,"cache_read_5h":1000000,"cache_write_5h":0,"cost_5h":0.42,"messages_5h":61,"tokens_today":4300000,"input_today":700000,"output_today":100000,"cache_read_today":3500000,"cache_write_today":0,"cost_today":1.37,"messages_today":212,"tokens_week":286400000,"input_week":32200000,"output_week":1500000,"cache_read_week":252700000,"cache_write_week":0,"cost_week":8.72,"messages_week":6439,"openrouter_today":1,"models_week":"[{\"provider\":\"opencode\",\"id\":\"nemotron-3-ultra-free\",\"tokens\":200000000},{\"provider\":\"openrouter\",\"id\":\"nvidia/nemotron-3-super-120b-a12b:free\",\"tokens\":86400000}]"}]
    """#

    /// The provider keys file that OpenCode is run with (`opencode-keys.env`).
    static let keysEnv = #"""
    # Provider keys OpenCode is run with (fake values).
    OPENROUTER_API_KEY=FAKE-OPENROUTER-KEY
    MISTRAL_API_KEY="FAKE-MISTRAL-KEY"
    """#

    /// OpenCode's own sign-in file (`opencode-auth.json`), with an OpenRouter key and an Anthropic sign-in.
    static let authJSON = #"""
    {"openrouter":{"type":"api","key":"FAKE-OPENROUTER-KEY-FROM-AUTH"},"anthropic":{"type":"oauth","refresh":"FAKE-REFRESH","access":"FAKE-ACCESS","expires":1791762238157}}
    """#

    /// The key answer of a free-tier key (`openrouter-key-free-tier.json`).
    static let freeTierKey = #"""
    {"data":{"label":"sk-or-v1-abc...xyz","is_management_key":false,"is_provisioning_key":false,"limit":0,"limit_reset":null,"limit_remaining":0,"include_byok_in_limit":false,"budgets":[{"scope":"key_limit","guardrail_id":null,"budget_id":null,"limit_usd":0,"spend_usd":0,"remaining_usd":0,"reset_interval":null,"resets_at":null,"include_byok":false}],"effective_budget":{"scope":"key_limit","guardrail_id":null,"budget_id":null,"limit_usd":0,"spend_usd":0,"remaining_usd":0,"reset_interval":null,"resets_at":null,"include_byok":false},"usage":0,"usage_daily":0,"usage_weekly":0,"usage_monthly":0,"byok_usage":0,"byok_usage_daily":0,"byok_usage_weekly":0,"byok_usage_monthly":0,"is_free_tier":true,"expires_at":null,"creator_user_id":"user_FAKE","organization_id":null,"workspace_id":"00000000-0000-0000-0000-000000000000","allowed_data_regions":["global"],"free_model_daily_requests":{"used":12,"limit":50,"remaining":38},"rate_limit":{"requests":-1,"interval":"10s","note":"This field is deprecated and safe to ignore."}}}
    """#

    /// The key answer of a paid key with a weekly spending limit (`openrouter-key-with-budget.json`).
    static let budgetKey = #"""
    {"data":{"label":"sk-or-v1-abc...xyz","is_management_key":false,"is_provisioning_key":false,"limit":20,"limit_reset":"weekly","limit_remaining":13.75,"include_byok_in_limit":false,"budgets":[{"scope":"key_limit","guardrail_id":null,"budget_id":null,"limit_usd":20,"spend_usd":6.25,"remaining_usd":13.75,"reset_interval":"weekly","resets_at":"2026-10-19T00:00:00.000Z","include_byok":false}],"effective_budget":{"scope":"key_limit","guardrail_id":null,"budget_id":null,"limit_usd":20,"spend_usd":6.25,"remaining_usd":13.75,"reset_interval":"weekly","resets_at":"2026-10-19T00:00:00.000Z","include_byok":false},"usage":6.25,"usage_daily":1.5,"usage_weekly":6.25,"usage_monthly":6.25,"is_free_tier":false,"expires_at":null,"free_model_daily_requests":{"used":0,"limit":1000,"remaining":1000}}}
    """#

    /// The credits answer of an account with nothing loaded, with the usage of the sanitized real answer.
    static let creditsFree = #"""
    {"data":{"total_credits":0,"total_usage":0.02373495}}
    """#

    /// The credits answer of an account with credit loaded (`openrouter-credits.json`).
    static let creditsPaid = #"""
    {"data":{"total_credits":25,"total_usage":7.5}}
    """#
}

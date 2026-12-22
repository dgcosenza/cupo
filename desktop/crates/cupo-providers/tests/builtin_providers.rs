//! Offline unit & integration tests for all built-in providers and cross-platform TemplateDetector.

use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::Arc;

use chrono::{TimeZone, Utc};
use rusqlite::Connection;
use tempfile::TempDir;

use cupo_core::catalog::{AgentTemplateCatalog, ProviderSettingKey};
use cupo_core::models::{
    AgentAccount, ManualWindow, ProviderError, ProviderKind, ReadingState, SnapshotSource,
    WindowKind,
};
use cupo_providers::builtin::{
    AntigravityProvider, ClaudeCodeProvider, CodexProvider, DeepSeekProvider, GeminiAppProvider,
    GeminiCliProvider, GitHubCopilotProvider, GrokBotProvider, GrokBuildProvider, ManualProvider,
    MoonshotProvider, OpenCodeProvider, OpenRouterProvider, SiliconFlowProvider,
};
use cupo_providers::env::fakes::{
    FakeHttpClient, FakeProcessRunner, FakeSecretStore, FixedClock, InMemoryFileAccess,
};
use cupo_providers::env::{validate_outbound_url, HttpResponse, ProcessOutput, ProviderEnv};
use cupo_providers::{TemplateDetector, UsageProvider};

fn make_env(
    http: Arc<FakeHttpClient>,
    secrets: Arc<FakeSecretStore>,
    files: Arc<InMemoryFileAccess>,
    processes: Arc<FakeProcessRunner>,
    now: chrono::DateTime<Utc>,
) -> ProviderEnv {
    ProviderEnv {
        http,
        secrets,
        files,
        processes,
        clock: Arc::new(FixedClock(now)),
        home_dir: PathBuf::from("/home/tester"),
        user_agent: "Cupo/1.0".into(),
        env_vars: BTreeMap::new(),
    }
}

#[tokio::test]
async fn claude_code_reads_credentials_and_maps_windows_and_facts() {
    let now = Utc.with_ymd_and_hms(2026, 10, 12, 15, 0, 0).unwrap();
    let http = Arc::new(FakeHttpClient::new());
    http.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{
            "five_hour": { "utilization": 42.0, "resets_at": "2026-10-12T17:10:00Z" },
            "seven_day": { "utilization": 61.0, "resets_at": "2026-10-15T19:00:00Z" },
            "seven_day_breakdown": {
                "rows": [
                    { "key": "claude_code", "display_name": "Claude Code", "percent": 100 }
                ]
            },
            "extra_usage": { "is_enabled": true, "utilization": 12.4 }
        }"#
        .to_vec(),
    }));

    let secrets = Arc::new(FakeSecretStore::new());
    secrets.insert(
        ClaudeCodeProvider::DEFAULT_KEYCHAIN_SERVICE,
        None,
        r#"{"claudeAiOauth":{"accessToken":"sk-ant-test","expiresAt":1893456000000,"subscriptionType":"max","rateLimitTier":"default_claude_max_5x"}}"#,
    );

    let env = make_env(
        http,
        secrets,
        Arc::new(InMemoryFileAccess::new()),
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    assert!(ClaudeCodeProvider.detect(&env).await.is_detected);

    let acc = AgentAccount::new("Claude", ProviderKind::ClaudeCode);
    let reading = ClaudeCodeProvider.fetch_usage(&acc, &env).await.unwrap();
    assert_eq!(reading.plan_name.as_deref(), Some("Max (5x)"));
    assert_eq!(reading.windows.len(), 2);
    assert!((reading.windows[0].used_fraction - 0.42).abs() < 1e-6);
    assert_eq!(reading.facts.len(), 2);
}

#[tokio::test]
async fn codex_reads_http_and_falls_back_to_app_server_on_401() {
    let now = Utc.with_ymd_and_hms(2026, 10, 12, 15, 0, 0).unwrap();
    let http = Arc::new(FakeHttpClient::new());
    http.enqueue(Ok(HttpResponse {
        status: 401,
        headers: BTreeMap::new(),
        body: b"{}".to_vec(),
    }));

    let files = Arc::new(InMemoryFileAccess::new());
    files.insert(
        "/home/tester/.codex/auth.json",
        br#"{"tokens":{"access_token":"expired-tok","account_id":"acct_1"}}"#.to_vec(),
    );

    let procs = Arc::new(FakeProcessRunner::new());
    procs.register_tool("codex", "/usr/local/bin/codex");
    procs.enqueue_converse(Ok(vec![
        r#"{"jsonrpc":"2.0","id":0,"result":{}}"#.into(),
        r#"{"jsonrpc":"2.0","id":1,"result":{"rateLimits":{"planType":"plus","primary":{"usedPercent":88,"windowDurationMins":300,"resetsAt":1791823500},"secondary":{"usedPercent":35,"windowDurationMins":10080,"resetsAt":1792170600}}}}"#.into(),
    ]));

    let env = make_env(http, Arc::new(FakeSecretStore::new()), files, procs, now);
    assert!(CodexProvider.detect(&env).await.is_detected);
    let acc = AgentAccount::new("Codex", ProviderKind::Codex);
    let reading = CodexProvider.fetch_usage(&acc, &env).await.unwrap();
    assert_eq!(reading.source, SnapshotSource::CliBridge);
    assert_eq!(reading.plan_name.as_deref(), Some("Plus"));
    assert_eq!(reading.windows.len(), 2);
    assert!((reading.windows[0].used_fraction - 0.88).abs() < 1e-6);
}

#[tokio::test]
async fn antigravity_parses_cli_json_and_handles_not_started_and_disabled() {
    let now = Utc.with_ymd_and_hms(2026, 10, 12, 15, 0, 0).unwrap();
    let procs = Arc::new(FakeProcessRunner::new());
    procs.register_tool("agy", "/usr/local/bin/agy");
    procs.enqueue_output(Ok(ProcessOutput {
        exit_code: 0,
        stdout: br#"{"status":"SUCCESS","command":{"data":{"groups":[
            {"name":"Gemini Models","description":"Models within this group: Gemini 2.5 Pro","buckets":[
                {"id":"gemini-5h","window":"5h","remaining_fraction":1.0,"reset_time":"2026-10-12T20:00:00Z"},
                {"id":"gemini-weekly","window":"weekly","remaining_fraction":0.55,"reset_time":"2026-10-16T20:00:00Z"}
            ]},
            {"name":"Claude and GPT models","buckets":[
                {"id":"claude-5h","window":"5h","remaining_fraction":1.0,"disabled":true},
                {"id":"claude-weekly","window":"weekly","remaining_fraction":0.0,"reset_time":"2026-10-14T15:00:00Z"}
            ]}
        ]}}}"#.to_vec(),
        stderr: vec![],
    }));

    let env = make_env(
        Arc::new(FakeHttpClient::new()),
        Arc::new(FakeSecretStore::new()),
        Arc::new(InMemoryFileAccess::new()),
        procs,
        now,
    );
    let acc = AgentAccount::new("Antigravity", ProviderKind::Antigravity);
    let reading = AntigravityProvider.fetch_usage(&acc, &env).await.unwrap();
    assert_eq!(reading.windows.len(), 4);
    assert_eq!(reading.windows[0].resets_at, None); // not started (5h ahead & 100% remaining)
    assert!(reading.windows[2].is_disabled);
    assert_eq!(reading.facts.len(), 1);
}

#[tokio::test]
async fn gemini_cli_groups_shared_model_quotas() {
    let now = Utc.with_ymd_and_hms(2026, 10, 12, 15, 0, 0).unwrap();
    let files = Arc::new(InMemoryFileAccess::new());
    files.insert(
        "/home/tester/.gemini/oauth_creds.json",
        br#"{"access_token":"ya29.valid","expiry_date":1893456000000}"#.to_vec(),
    );
    let http = Arc::new(FakeHttpClient::new());
    http.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{"currentTier":{"name":"Standard"},"paidTier":{"name":"Gemini Pro"},"cloudaicompanionProject":"proj-123"}"#.to_vec(),
    }));
    http.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{"buckets":[
            {"modelId":"gemini-2.5-pro","remainingFraction":0.75,"resetTime":"2026-10-13T00:00:00Z"},
            {"modelId":"gemini-2.5-flash","remainingFraction":0.75,"resetTime":"2026-10-13T00:00:00Z"}
        ]}"#.to_vec(),
    }));

    let env = make_env(
        http,
        Arc::new(FakeSecretStore::new()),
        files,
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    let acc = AgentAccount::new("Gemini CLI", ProviderKind::GeminiCli);
    let reading = GeminiCliProvider.fetch_usage(&acc, &env).await.unwrap();
    assert_eq!(reading.plan_name.as_deref(), Some("Gemini Pro"));
    assert_eq!(reading.windows.len(), 1);
    assert_eq!(reading.windows[0].title, "Gemini 2.5 Pro, Gemini 2.5 Flash");
    assert_eq!(reading.windows[0].kind, WindowKind::Daily);
}

#[tokio::test]
async fn grok_build_and_github_copilot_and_balance_apis_parse_correctly() {
    let now = Utc.with_ymd_and_hms(2026, 10, 12, 15, 0, 0).unwrap();

    // Grok Build
    let files = Arc::new(InMemoryFileAccess::new());
    files.insert(
        "/home/tester/.grok/auth.json",
        br#"{"default":{"key":"xai-tok","email":"dev@example.com"}}"#.to_vec(),
    );
    let http = Arc::new(FakeHttpClient::new());
    http.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{"config":{"creditUsagePercent":73.5,"currentPeriod":{"type":"weekly","end":"2026-10-19T00:00:00Z"}}}"#.to_vec(),
    }));
    let env = make_env(
        http,
        Arc::new(FakeSecretStore::new()),
        files,
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    let grok_reading = GrokBuildProvider
        .fetch_usage(&AgentAccount::new("Grok", ProviderKind::GrokBuild), &env)
        .await
        .unwrap();
    assert!((grok_reading.windows[0].used_fraction - 0.735).abs() < 1e-6);

    // GitHub Copilot
    let http_gh = Arc::new(FakeHttpClient::new());
    http_gh.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{"copilot_plan":"pro","login":"octocat","quota_reset_date_utc":"2026-11-01T00:00:00Z","quota_snapshots":{"premium_interactions":{"entitlement":300,"remaining":225,"percent_remaining":75}}}"#.to_vec(),
    }));
    let procs_gh = Arc::new(FakeProcessRunner::new());
    procs_gh.register_tool("gh", "/usr/bin/gh");
    procs_gh.enqueue_output(Ok(ProcessOutput {
        exit_code: 0,
        stdout: b"gho_token123\n".to_vec(),
        stderr: vec![],
    }));
    let env_gh = make_env(
        http_gh,
        Arc::new(FakeSecretStore::new()),
        Arc::new(InMemoryFileAccess::new()),
        procs_gh,
        now,
    );
    let gh_reading = GitHubCopilotProvider
        .fetch_usage(
            &AgentAccount::new("Copilot", ProviderKind::GitHubCopilot),
            &env_gh,
        )
        .await
        .unwrap();
    assert_eq!(gh_reading.windows.len(), 1);
    assert_eq!(
        gh_reading.windows[0].note.as_deref(),
        Some("225 of 300 left")
    );

    // Balance APIs (OpenRouter, DeepSeek, Moonshot, SiliconFlow)
    let secrets = Arc::new(FakeSecretStore::new());
    secrets.insert(OpenRouterProvider::DEFAULT_SERVICE, None, "sk-or-test");
    secrets.insert(DeepSeekProvider::DEFAULT_SERVICE, None, "sk-ds-test");
    secrets.insert(MoonshotProvider::DEFAULT_SERVICE, None, "sk-ms-test");
    secrets.insert(SiliconFlowProvider::DEFAULT_SERVICE, None, "sk-sf-test");

    let http_bal = Arc::new(FakeHttpClient::new());
    http_bal.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{"data":{"limit":50,"limit_remaining":30,"usage":20,"limit_reset":"monthly"}}"#
            .to_vec(),
    }));
    http_bal.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{"data":{"total_credits":100,"total_usage":20}}"#.to_vec(),
    }));
    http_bal.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body:
            br#"{"is_available":true,"balance_infos":[{"currency":"USD","total_balance":"12.50"}]}"#
                .to_vec(),
    }));
    http_bal.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{"data":{"available_balance":0.0,"cash_balance":0.0}}"#.to_vec(),
    }));
    http_bal.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{"data":{"balance":"15.20","status":"normal"}}"#.to_vec(),
    }));

    let env_bal = make_env(
        http_bal,
        secrets,
        Arc::new(InMemoryFileAccess::new()),
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    let or_r = OpenRouterProvider
        .fetch_usage(&AgentAccount::new("OR", ProviderKind::OpenRouter), &env_bal)
        .await
        .unwrap();
    assert_eq!(or_r.windows.len(), 1);
    let ds_r = DeepSeekProvider
        .fetch_usage(&AgentAccount::new("DS", ProviderKind::DeepSeek), &env_bal)
        .await
        .unwrap();
    assert_eq!(ds_r.facts[0].value, "$12.50");
    let ms_r = MoonshotProvider
        .fetch_usage(&AgentAccount::new("MS", ProviderKind::Moonshot), &env_bal)
        .await
        .unwrap();
    assert_eq!(ms_r.windows.len(), 1); // non-positive balance triggers attention window
    let sf_r = SiliconFlowProvider
        .fetch_usage(
            &AgentAccount::new("SF", ProviderKind::SiliconFlow),
            &env_bal,
        )
        .await
        .unwrap();
    assert!(sf_r.windows.is_empty());
}

#[tokio::test]
async fn opencode_queries_real_readonly_sqlite_and_computes_budgets() {
    let tmp = TempDir::new().unwrap();
    let db_path = tmp.path().join("opencode.db");
    let now = Utc.with_ymd_and_hms(2026, 10, 12, 15, 0, 0).unwrap();
    let msg_ts = (now - chrono::Duration::hours(1)).timestamp_millis();

    let conn = Connection::open(&db_path).unwrap();
    conn.execute_batch(
        "CREATE TABLE session_message (time_created INTEGER, type TEXT, data TEXT);",
    )
    .unwrap();
    conn.execute(
        "INSERT INTO session_message VALUES (?1, 'assistant', ?2)",
        rusqlite::params![
            msg_ts,
            r#"{"model":{"providerID":"anthropic","id":"claude"},"tokens":{"input":500000,"output":250000,"cache":{"read":1000000,"write":250000}},"cost":1.25}"#
        ],
    )
    .unwrap();
    drop(conn);

    let mut acc = AgentAccount::new("OpenCode", ProviderKind::OpenCode);
    acc.settings.insert(
        ProviderSettingKey::DATABASE_PATH.to_string(),
        db_path.to_string_lossy().to_string(),
    );
    acc.settings.insert(
        ProviderSettingKey::DAILY_TOKEN_BUDGET.to_string(),
        "2M".to_string(),
    );

    let env = ProviderEnv {
        http: Arc::new(FakeHttpClient::new()),
        secrets: Arc::new(FakeSecretStore::new()),
        files: Arc::new(cupo_providers::OsFileAccess),
        processes: Arc::new(FakeProcessRunner::new()),
        clock: Arc::new(FixedClock(now)),
        home_dir: tmp.path().to_path_buf(),
        user_agent: "Cupo/1.0".into(),
        env_vars: BTreeMap::new(),
    };

    let reading = OpenCodeProvider.fetch_usage(&acc, &env).await.unwrap();
    assert_eq!(reading.windows.len(), 1);
    assert!((reading.windows[0].used_fraction - 0.50).abs() < 1e-6);
    assert_eq!(reading.windows[0].estimated_tokens_left, Some(1_000_000));
    assert!(reading.windows[0].tokens_left_is_exact);
}

#[tokio::test]
async fn manual_provider_and_cross_platform_template_detector_and_ssrf_guard() {
    let now = Utc.with_ymd_and_hms(2026, 10, 12, 15, 0, 0).unwrap();
    let mut acc = AgentAccount::new("Custom", ProviderKind::Manual);
    acc.manual_windows.push(ManualWindow {
        id: uuid::Uuid::new_v4(),
        title: "Daily".into(),
        kind: WindowKind::Daily,
        period_seconds: 86_400.0,
        anchor: now + chrono::Duration::hours(6),
        used_percent: 30.0,
        used_updated_at: ManualWindow::never_entered(),
        follows_calendar_month: false,
        schedule_is_placeholder: true,
    });
    let files = Arc::new(InMemoryFileAccess::new());
    files.insert(
        "/home/tester/.local/share/applications/cursor.desktop",
        b"[Desktop Entry]".to_vec(),
    );
    let env = make_env(
        Arc::new(FakeHttpClient::new()),
        Arc::new(FakeSecretStore::new()),
        files,
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    let reading = ManualProvider.fetch_usage(&acc, &env).await.unwrap();
    assert_eq!(reading.windows[0].reading, ReadingState::Missing);
    assert_eq!(reading.windows[0].resets_at, None);

    // Linux XDG `.desktop` detection for Cursor template
    let cursor = AgentTemplateCatalog::template("cursor").unwrap();
    assert!(TemplateDetector::detect(cursor, &env).is_detected);

    // SSRF / HTTPS URL validation
    assert!(validate_outbound_url("https://api.anthropic.com/v1/usage", false).is_ok());
    assert!(matches!(
        validate_outbound_url("http://evil.example.com/v1", true),
        Err(ProviderError::InvalidResponse(_))
    ));
    assert!(validate_outbound_url("http://127.0.0.1:8080/health", true).is_ok());
    assert!(validate_outbound_url("https://user:pass@api.example.com/", true).is_err());
}

#[tokio::test]
async fn gemini_cli_renews_oauth_via_windows_shim_and_retries_quota_401() {
    let now = Utc.with_ymd_and_hms(2026, 12, 22, 16, 0, 0).unwrap();
    let files = Arc::new(InMemoryFileAccess::new());
    // Expired token -> triggers OAuth refresh via shim -> minified/single-quoted oauth2.js
    files.insert(
        "/home/tester/.gemini/oauth_creds.json",
        br#"{"access_token":"ya29.expired","refresh_token":"1//rt-valid","expiry_date":1700000000000}"#
            .to_vec(),
    );
    files.insert(
        "/home/tester/AppData/Roaming/npm/gemini.cmd",
        br#"@echo off
"%~dp0\node_modules\@google\gemini-cli\dist\index.js" %*
"#
        .to_vec(),
    );
    files.insert(
        "/home/tester/AppData/Roaming/npm/node_modules/@google/gemini-cli/dist/index.js",
        b"console.log('gemini');".to_vec(),
    );
    files.insert(
        "/home/tester/AppData/Roaming/npm/node_modules/@google/gemini-cli-core/dist/src/code_assist/oauth2.js",
        b"const OAUTH_CLIENT_ID='12345.apps.googleusercontent.com',OAUTH_CLIENT_SECRET='GOCSPX-public-cli';".to_vec(),
    );

    let procs = Arc::new(FakeProcessRunner::new());
    procs.register_tool("gemini", "/home/tester/AppData/Roaming/npm/gemini.cmd");

    let http = Arc::new(FakeHttpClient::new());
    // 1. OAuth refresh response
    http.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{"access_token":"ya29.fresh"}"#.to_vec(),
    }));
    // 2. loadCodeAssist response (omits cloudaicompanionProject -> tests GOOGLE_CLOUD_PROJECT fallback!)
    http.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{"currentTier":{"name":"Gemini Pro"}}"#.to_vec(),
    }));
    // 3. retrieveUserQuota response
    http.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{"buckets":[{"modelId":"gemini-2.5-pro","remainingFraction":0.64,"resetTime":"2026-12-23T00:00:00Z"}]}"#.to_vec(),
    }));

    let mut env = make_env(
        http.clone(),
        Arc::new(FakeSecretStore::new()),
        files,
        procs,
        now,
    );
    env.env_vars
        .insert("GOOGLE_CLOUD_PROJECT".into(), "my-gcp-project".into());

    let acc = AgentAccount::new("Gemini CLI", ProviderKind::GeminiCli);
    let reading = GeminiCliProvider.fetch_usage(&acc, &env).await.unwrap();
    assert_eq!(reading.plan_name.as_deref(), Some("Gemini Pro"));
    assert_eq!(reading.source, SnapshotSource::LiveApi);
    assert_eq!(reading.windows.len(), 1);
    assert!((reading.windows[0].used_fraction - 0.36).abs() < 1e-6);
    assert_eq!(http.recorded_requests().len(), 3);
}

#[tokio::test]
async fn gemini_app_auto_detects_oauth_then_antigravity_and_only_falls_back_when_unauthenticated() {
    let now = Utc.with_ymd_and_hms(2026, 12, 22, 16, 0, 0).unwrap();

    // Case 1: OAuth creds present -> auto-fetches live Code Assist quota (never stuck in manual!)
    let files_oauth = Arc::new(InMemoryFileAccess::new());
    files_oauth.insert(
        "/home/tester/.gemini/oauth_creds.json",
        br#"{"access_token":"ya29.valid","expiry_date":1893456000000}"#.to_vec(),
    );
    let http_oauth = Arc::new(FakeHttpClient::new());
    http_oauth.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{"currentTier":{"name":"Standard"},"paidTier":{"name":"Gemini AI Pro"},"cloudaicompanionProject":"proj-1"}"#.to_vec(),
    }));
    http_oauth.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{"buckets":[{"modelId":"gemini-2.5-pro","remainingFraction":0.84,"resetTime":"2026-12-22T21:00:00Z"}]}"#.to_vec(),
    }));
    let env_oauth = make_env(
        http_oauth,
        Arc::new(FakeSecretStore::new()),
        files_oauth,
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    assert!(GeminiAppProvider.detect(&env_oauth).await.is_detected);
    let reading_oauth = GeminiAppProvider
        .fetch_usage(
            &AgentAccount::new("Gemini", ProviderKind::GeminiApp),
            &env_oauth,
        )
        .await
        .unwrap();
    assert_eq!(reading_oauth.source, SnapshotSource::LiveApi);
    assert_eq!(reading_oauth.plan_name.as_deref(), Some("Gemini AI Pro"));
    assert!((reading_oauth.windows[0].used_fraction - 0.16).abs() < 1e-6);

    // Case 2: No OAuth creds, Antigravity `agy` present -> extracts live Gemini 5h & Weekly windows
    let procs_agy = Arc::new(FakeProcessRunner::new());
    procs_agy.register_tool("agy", "/usr/local/bin/agy");
    procs_agy.enqueue_output(Ok(ProcessOutput {
        exit_code: 0,
        stdout: br#"{"status":"SUCCESS","command":{"data":{"groups":[
            {"name":"Gemini Models","buckets":[
                {"id":"gemini-5h","window":"5h","remaining_fraction":0.84,"reset_time":"2026-12-22T17:36:00Z"},
                {"id":"gemini-weekly","window":"weekly","remaining_fraction":0.36,"reset_time":"2026-12-24T17:26:00Z"}
            ]},
            {"name":"Claude and GPT models","buckets":[
                {"id":"claude-weekly","window":"weekly","remaining_fraction":1.0,"reset_time":"2026-12-24T17:10:00Z"}
            ]}
        ]}}}"#
            .to_vec(),
        stderr: vec![],
    }));
    let env_agy = make_env(
        Arc::new(FakeHttpClient::new()),
        Arc::new(FakeSecretStore::new()),
        Arc::new(InMemoryFileAccess::new()),
        procs_agy,
        now,
    );
    assert!(GeminiAppProvider.detect(&env_agy).await.is_detected);
    let reading_agy = GeminiAppProvider
        .fetch_usage(
            &AgentAccount::new("Gemini", ProviderKind::GeminiApp),
            &env_agy,
        )
        .await
        .unwrap();
    assert_eq!(reading_agy.source, SnapshotSource::CliBridge);
    assert_eq!(reading_agy.windows.len(), 2);
    assert_eq!(reading_agy.windows[0].kind, WindowKind::FiveHour);
    assert!((reading_agy.windows[0].used_fraction - 0.16).abs() < 1e-6);
    assert_eq!(reading_agy.windows[1].kind, WindowKind::Weekly);
    assert!((reading_agy.windows[1].used_fraction - 0.64).abs() < 1e-6);

    // Case 3: Truly unauthenticated with manual windows -> graceful manual fallback
    let env_empty = make_env(
        Arc::new(FakeHttpClient::new()),
        Arc::new(FakeSecretStore::new()),
        Arc::new(InMemoryFileAccess::new()),
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    let mut manual_acc = AgentAccount::new("Gemini", ProviderKind::GeminiApp);
    manual_acc.manual_windows.push(ManualWindow {
        id: uuid::Uuid::new_v4(),
        title: "5-hour window".into(),
        kind: WindowKind::FiveHour,
        period_seconds: 18_000.0,
        anchor: now + chrono::Duration::hours(3),
        used_percent: 25.0,
        used_updated_at: now - chrono::Duration::minutes(5),
        follows_calendar_month: false,
        schedule_is_placeholder: false,
    });
    let fallback = GeminiAppProvider
        .fetch_usage(&manual_acc, &env_empty)
        .await
        .unwrap();
    assert_eq!(fallback.source, SnapshotSource::Manual);
    assert!((fallback.windows[0].used_fraction - 0.25).abs() < 1e-6);
}

fn encode_base32_lower(bytes: &[u8]) -> String {
    const ALPHABET: &[u8] = b"abcdefghijklmnopqrstuvwxyz234567";
    let mut out = String::new();
    let mut buffer: u32 = 0;
    let mut bits: u32 = 0;
    for &b in bytes {
        buffer = (buffer << 8) | u32::from(b);
        bits += 8;
        while bits >= 5 {
            bits -= 5;
            out.push(ALPHABET[((buffer >> bits) & 0x1f) as usize] as char);
        }
    }
    if bits > 0 {
        out.push(ALPHABET[((buffer << (5 - bits)) & 0x1f) as usize] as char);
    }
    out
}

#[tokio::test]
async fn grok_bot_reads_base32_sand_client_persistence_blobs_separately_from_grok_build() {
    use cupo_providers::builtin::grok_build::decode_base32;

    let now = Utc.with_ymd_and_hms(2026, 12, 22, 16, 50, 0).unwrap();
    // Verify standard RFC 4648 base32 test vector ("hello" -> "NBSWY3DP")
    assert_eq!(
        decode_base32("NBSWY3DP").as_deref(),
        Some(b"hello".as_slice())
    );
    assert!(decode_base32("INVALID!").is_none());

    let blob_name = format!("{}.blob", encode_base32_lower(b"acct1.weekly-usage.cache"));
    assert_eq!(
        GrokBotProvider::key_from_filename(&blob_name).as_deref(),
        Some("acct1.weekly-usage.cache")
    );

    let older_blob = format!("{}.blob", encode_base32_lower(b"acct2.weekly-usage.cache"));
    assert_eq!(
        GrokBotProvider::key_from_filename(&older_blob).as_deref(),
        Some("acct2.weekly-usage.cache")
    );

    let files = Arc::new(InMemoryFileAccess::new());
    let support = "/home/tester/grok-bot-data";
    let persistence = format!("{support}/sand-client-persistence");

    files.insert_with_mtime(
        format!("{persistence}/{older_blob}"),
        br#"{"value":{"kind":"present","reading":{"readAtMs":1797950000000,"usage":{"percentUsed":40,"nextResetMs":1797985200000,"grokPlanLabel":"Old Plan"}}}}"#.to_vec(),
        now - chrono::Duration::hours(3),
    );
    files.insert_with_mtime(
        format!("{persistence}/{blob_name}"),
        br#"{"value":{"kind":"present","reading":{"readAtMs":1797967200000,"usage":{"percentUsed":93,"nextResetMs":1797985200000,"grokPlanLabel":"Grok Bot Plan"}}}}"#.to_vec(),
        now - chrono::Duration::minutes(29),
    );
    // Separate Grok Build credentials + settings_cache.json
    files.insert(
        "/home/tester/.grok/auth.json",
        br#"{"default":{"key":"xai-tok","email":"dev@example.com"}}"#.to_vec(),
    );
    files.insert(
        "/home/tester/.grok/settings_cache.json",
        br#"{"payload":"{\"settings\":{\"subscription_tier_display\":\"SuperGrok\"}}"}"#.to_vec(),
    );

    let http = Arc::new(FakeHttpClient::new());
    http.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{"config":{"creditUsagePercent":93.0,"currentPeriod":{"start":"2026-12-15T21:20:00Z","end":"2026-12-22T21:20:00Z"}}}"#.to_vec(),
    }));

    let env = make_env(
        http,
        Arc::new(FakeSecretStore::new()),
        files,
        Arc::new(FakeProcessRunner::new()),
        now,
    );

    let mut bot_acc = AgentAccount::new("Grok Bot", ProviderKind::GrokBot);
    bot_acc
        .settings
        .insert(ProviderSettingKey::SUPPORT_PATH.into(), support.into());
    let bot_reading = GrokBotProvider.fetch_usage(&bot_acc, &env).await.unwrap();
    assert_eq!(bot_reading.source, SnapshotSource::LocalCache);
    assert_eq!(bot_reading.plan_name.as_deref(), Some("Grok Bot Plan"));
    assert!((bot_reading.windows[0].used_fraction - 0.93).abs() < 1e-6);
    assert!(bot_reading.data_as_of.is_some());

    let build_reading = GrokBuildProvider
        .fetch_usage(
            &AgentAccount::new("Grok Build", ProviderKind::GrokBuild),
            &env,
        )
        .await
        .unwrap();
    assert_eq!(build_reading.source, SnapshotSource::LiveApi);
    assert_eq!(build_reading.plan_name.as_deref(), Some("SuperGrok"));
    assert_eq!(build_reading.windows[0].kind, WindowKind::Weekly);
    assert!((build_reading.windows[0].used_fraction - 0.93).abs() < 1e-6);
}

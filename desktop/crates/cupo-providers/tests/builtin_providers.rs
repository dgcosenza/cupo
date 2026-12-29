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
    MoonshotProvider, MuseCodeProvider, OpenCodeProvider, OpenRouterProvider, SiliconFlowProvider,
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

    // Case 4: FreeBSD /usr/local/share/applications desktop entry detection (non-macOS/Windows)
    #[cfg(all(not(target_os = "macos"), not(target_os = "windows")))]
    {
        let files_bsd = Arc::new(InMemoryFileAccess::new());
        files_bsd.insert(
            "/usr/local/share/applications/gemini.desktop",
            b"[Desktop Entry]\nName=Gemini\n".to_vec(),
        );
        let env_bsd = make_env(
            Arc::new(FakeHttpClient::new()),
            Arc::new(FakeSecretStore::new()),
            files_bsd,
            Arc::new(FakeProcessRunner::new()),
            now,
        );
        let det_bsd = GeminiAppProvider.detect(&env_bsd).await;
        assert!(det_bsd.is_detected);
        assert!(det_bsd.summary.contains("Gemini desktop entry"));
    }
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

#[tokio::test]
async fn muse_code_live_api_idle_window_auth_errors_and_rate_limit() {
    let now = Utc.with_ymd_and_hms(2026, 12, 23, 12, 0, 0).unwrap();

    // 1. Active live POST /muse-code/key with subs_usage + weekly + requests_remaining + tier mapping
    let files = Arc::new(InMemoryFileAccess::new());
    files.insert(
        "/home/tester/.config/muse/auth.json",
        br#"{"token":"dca:test-fixture-rust-001","email":"dev@example.com"}"#.to_vec(),
    );
    let http = Arc::new(FakeHttpClient::new());
    http.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{
            "auth_status": "authenticated",
            "tier": "power_usage",
            "subs_usage": {
                "window_seconds": 18000,
                "used_percent": 42.5,
                "reset_in_seconds": 7200,
                "requests_remaining": 148,
                "requests_limit": 250,
                "weekly": {
                    "window_seconds": 604800,
                    "used_percent": 18.0,
                    "reset_in_seconds": 345600
                }
            }
        }"#
        .to_vec(),
    }));
    let env = make_env(
        http.clone(),
        Arc::new(FakeSecretStore::new()),
        files,
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    assert!(MuseCodeProvider.detect(&env).await.is_detected);
    let acc = AgentAccount::new("Muse Code", ProviderKind::MuseCode);
    let reading = MuseCodeProvider.fetch_usage(&acc, &env).await.unwrap();
    assert_eq!(reading.source, SnapshotSource::LiveApi);
    assert_eq!(reading.plan_name.as_deref(), Some("Power"));
    assert_eq!(reading.account_label.as_deref(), Some("dev@example.com"));
    assert_eq!(reading.windows.len(), 2);
    assert!((reading.windows[0].used_fraction - 0.425).abs() < 1e-6);
    assert!((reading.windows[1].used_fraction - 0.18).abs() < 1e-6);
    assert_eq!(reading.facts[0].label, "Requests remaining");
    assert_eq!(reading.facts[0].value, "148 of 250");
    let reqs = http.recorded_requests();
    assert_eq!(reqs[0].method, "POST");
    assert_eq!(reqs[0].url, MuseCodeProvider::ENDPOINT_URL);
    assert_eq!(
        reqs[0].headers.get("Authorization").map(String::as_str),
        Some("Bearer dca:test-fixture-rust-001")
    );

    // 2. Idle 200 response with subs_usage omitted -> clean 0% 5-hour window
    let http_idle = Arc::new(FakeHttpClient::new());
    http_idle.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{"auth_status":"authenticated","tier":"everyday_usage"}"#.to_vec(),
    }));
    let secrets_idle = Arc::new(FakeSecretStore::new());
    secrets_idle.insert(
        MuseCodeProvider::DEFAULT_KEYCHAIN_SERVICE,
        None,
        "dca:test-fixture-idle-002",
    );
    let env_idle = make_env(
        http_idle,
        secrets_idle,
        Arc::new(InMemoryFileAccess::new()),
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    assert!(MuseCodeProvider.detect(&env_idle).await.is_detected);
    let idle = MuseCodeProvider.fetch_usage(&acc, &env_idle).await.unwrap();
    assert_eq!(idle.plan_name.as_deref(), Some("Everyday"));
    assert_eq!(idle.windows.len(), 1);
    assert!((idle.windows[0].used_fraction - 0.0).abs() < 1e-9);
    assert_eq!(
        idle.windows[0].note.as_deref(),
        Some("No usage in current 5-hour window")
    );

    // 3. 401 with LLM_ key emits device-code guidance without leaking key
    let http_llm = Arc::new(FakeHttpClient::new());
    http_llm.enqueue(Ok(HttpResponse {
        status: 401,
        headers: BTreeMap::new(),
        body: br#"{"error":"unauthorized"}"#.to_vec(),
    }));
    let mut env_llm = make_env(
        http_llm,
        Arc::new(FakeSecretStore::new()),
        Arc::new(InMemoryFileAccess::new()),
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    env_llm
        .env_vars
        .insert("META_API_KEY".into(), "LLM_0000000003".into());
    let llm_err = MuseCodeProvider
        .fetch_usage(&acc, &env_llm)
        .await
        .unwrap_err();
    assert_eq!(llm_err.case_name(), "needsAuthentication");
    let llm_msg = llm_err.message();
    assert!(llm_msg.contains("muse login"));
    assert!(llm_msg.contains("dca:"));
    assert!(llm_msg.contains("LLM_"));
    assert!(!llm_msg.contains("LLM_0000000003"));

    // 4. 429 rate limited with Retry-After
    let http_rl = Arc::new(FakeHttpClient::new());
    http_rl.enqueue(Ok(HttpResponse {
        status: 429,
        headers: BTreeMap::from([("retry-after".into(), "75".into())]),
        body: br#"{"error":"rate_limited"}"#.to_vec(),
    }));
    let mut env_rl = make_env(
        http_rl,
        Arc::new(FakeSecretStore::new()),
        Arc::new(InMemoryFileAccess::new()),
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    env_rl
        .env_vars
        .insert("MUSE_TOKEN".into(), "dca:test-fixture-rl-004".into());
    let rl_err = MuseCodeProvider
        .fetch_usage(&acc, &env_rl)
        .await
        .unwrap_err();
    assert_eq!(
        rl_err,
        ProviderError::RateLimited {
            retry_after: Some(75.0)
        }
    );
}

#[tokio::test]
async fn muse_code_cli_sessions_and_manual_fallback_layers() {
    let now = Utc.with_ymd_and_hms(2026, 12, 23, 18, 0, 0).unwrap();
    let acc = AgentAccount::new("Muse Code", ProviderKind::MuseCode);

    // Layer 2: CLI fallback (`muse usage`) text & JSON output
    let procs_text = Arc::new(FakeProcessRunner::new());
    procs_text.register_tool("muse", "/usr/local/bin/muse");
    procs_text.enqueue_output(Ok(ProcessOutput {
        exit_code: 0,
        stdout: b"Tier: High\n5-hour window: 36% used (resets in 2h 15m)\nWeekly: 75% remaining - resets in 4d 6h\nRequests remaining: 82\n".to_vec(),
        stderr: vec![],
    }));
    let env_cli = make_env(
        Arc::new(FakeHttpClient::new()),
        Arc::new(FakeSecretStore::new()),
        Arc::new(InMemoryFileAccess::new()),
        procs_text,
        now,
    );
    assert!(MuseCodeProvider.detect(&env_cli).await.is_detected);
    let cli_reading = MuseCodeProvider.fetch_usage(&acc, &env_cli).await.unwrap();
    assert_eq!(cli_reading.source, SnapshotSource::CliBridge);
    assert_eq!(cli_reading.plan_name.as_deref(), Some("High"));
    assert_eq!(cli_reading.windows.len(), 2);
    assert!((cli_reading.windows[0].used_fraction - 0.36).abs() < 1e-6);
    assert!((cli_reading.windows[1].used_fraction - 0.25).abs() < 1e-6);

    // Layer 3: Local session log fallback (~/.local/share/muse/sessions/) including reasoning_tokens
    let files_sess = Arc::new(InMemoryFileAccess::new());
    files_sess.insert_with_mtime(
        "/home/tester/.local/share/muse/sessions/s1.jsonl",
        br#"{"timestamp":"2026-12-23T17:00:00Z","model":"meta-muse-large","usage":{"prompt_tokens":10000,"completion_tokens":5000,"reasoning_tokens":3000}}
{"timestamp":"2026-12-23T08:00:00Z","model":"meta-muse-large","usage":{"prompt_tokens":20000,"completion_tokens":10000,"reasoning_tokens":2000}}
"#
        .to_vec(),
        now,
    );
    files_sess.insert_with_mtime(
        "/home/tester/.local/share/muse/sessions/s2.json",
        br#"{"model":"meta-muse-fast","messages":[{"created_at":"2026-12-20T12:00:00Z","usage":{"prompt_tokens":40000,"completion_tokens":5000,"reasoning_tokens":5000}}]}"#
            .to_vec(),
        now,
    );
    let env_sess = make_env(
        Arc::new(FakeHttpClient::new()),
        Arc::new(FakeSecretStore::new()),
        files_sess,
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    assert!(MuseCodeProvider.detect(&env_sess).await.is_detected);
    let sess_reading = MuseCodeProvider.fetch_usage(&acc, &env_sess).await.unwrap();
    assert_eq!(sess_reading.source, SnapshotSource::LocalCache);
    let fmap: BTreeMap<_, _> = sess_reading
        .facts
        .iter()
        .map(|f| (f.label.as_str(), f.value.as_str()))
        .collect();
    assert_eq!(fmap.get("Last 5 hours"), Some(&"18k tokens"));
    assert_eq!(fmap.get("Today"), Some(&"50k tokens"));
    assert_eq!(fmap.get("This week"), Some(&"100k tokens"));
    assert_eq!(fmap.get("Reasoning tokens"), Some(&"10k tokens"));
    assert_eq!(fmap.get("Models"), Some(&"meta-muse-fast, meta-muse-large"));

    // Layer 4: Manual tracking fallback when unauthenticated (default & user-entered windows)
    let env_empty = make_env(
        Arc::new(FakeHttpClient::new()),
        Arc::new(FakeSecretStore::new()),
        Arc::new(InMemoryFileAccess::new()),
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    assert!(!MuseCodeProvider.detect(&env_empty).await.is_detected);
    let mut manual_acc = AgentAccount::new("Muse Code", ProviderKind::MuseCode);
    manual_acc
        .settings
        .insert(ProviderSettingKey::PLAN_NAME.into(), "Contributor".into());
    let default_manual = MuseCodeProvider
        .fetch_usage(&manual_acc, &env_empty)
        .await
        .unwrap();
    assert_eq!(default_manual.source, SnapshotSource::Manual);
    assert_eq!(default_manual.plan_name.as_deref(), Some("Contributor"));
    assert_eq!(default_manual.windows.len(), 2);
    assert_eq!(default_manual.windows[0].reading, ReadingState::Missing);

    manual_acc.manual_windows.push(ManualWindow {
        id: uuid::Uuid::new_v4(),
        title: "5-hour window".into(),
        kind: WindowKind::FiveHour,
        period_seconds: 18_000.0,
        anchor: now + chrono::Duration::hours(3),
        used_percent: 45.0,
        used_updated_at: now - chrono::Duration::minutes(10),
        follows_calendar_month: false,
        schedule_is_placeholder: false,
    });
    let entered_manual = MuseCodeProvider
        .fetch_usage(&manual_acc, &env_empty)
        .await
        .unwrap();
    assert_eq!(entered_manual.source, SnapshotSource::Manual);
    assert!((entered_manual.windows[0].used_fraction - 0.45).abs() < 1e-6);

    // Verify ProviderKind::MuseCode JSON round-trip
    let encoded = serde_json::to_string(&manual_acc).unwrap();
    assert!(encoded.contains("\"museCode\""));
    let decoded: AgentAccount = serde_json::from_str(&encoded).unwrap();
    assert_eq!(decoded.provider, ProviderKind::MuseCode);

    // Regression: absurdly large finite reset_in_seconds and CLI durations must never panic chrono.
    let huge_json: serde_json::Value = serde_json::json!({
        "auth_status": "authenticated",
        "subs_usage": {
            "used_percent": 20.0,
            "reset_in_seconds": 1e18,
            "weekly_used_percent": 15.0,
            "weekly_reset_in_seconds": 1e18
        }
    });
    let safe_reading =
        MuseCodeProvider::parse_cli_output(&huge_json.to_string(), None, now).unwrap();
    assert_eq!(safe_reading.windows.len(), 2);
    assert!(safe_reading.windows[0].resets_at.is_none());
    assert!(safe_reading.windows[1].resets_at.is_none());

    let huge_cli = MuseCodeProvider::parse_cli_output(
        "5-hour: 20% used · resets in 99999999999999d",
        None,
        now,
    )
    .unwrap();
    assert_eq!(huge_cli.windows.len(), 1);
    assert!(huge_cli.windows[0].resets_at.is_none());
}

#[tokio::test]
async fn grok_bot_supports_kblob_coexistence_crlf_malformed_guards_and_bounded_reads() {
    use chrono::DateTime;
    use cupo_providers::env::FileAccess;
    use std::path::{Path, PathBuf};
    use std::sync::Mutex;

    let now = Utc.with_ymd_and_hms(2026, 12, 23, 18, 0, 0).unwrap();
    let user_key = "sand.client.slice.account.grok%7Cuser_test123.weekly-usage.cache";
    let other_key = "sand.client.slice.account.grok%7Cuser_other456.weekly-usage.cache";

    // 1. Header & payload parser unit checks (LF, CRLF, JSON escapes, malformed/invalid UTF-8).
    assert_eq!(
        GrokBotProvider::key_from_kblob_header(format!("\"{user_key}\"\n{{}}").as_bytes())
            .as_deref(),
        Some(user_key)
    );
    assert_eq!(
        GrokBotProvider::key_from_kblob_header(format!("\"{user_key}\"\r\n{{}}").as_bytes())
            .as_deref(),
        Some(user_key)
    );
    assert_eq!(
        GrokBotProvider::key_from_kblob_header(
            br#""sand.client.slice.account.grok%7Cuser_test123\u002eweekly-usage.cache"
{}"#
        )
        .as_deref(),
        Some(user_key)
    );
    for invalid in [
        b"".as_slice(),
        b"\"acct.weekly-usage.cache\"",
        b"unquoted.weekly-usage.cache\n{}",
        b"{\"key\":\"acct.weekly-usage.cache\"}\n{}",
        b"123\n{}",
        b"null\n{}",
        b"\"unterminated\n{}",
        b"\"a\" \"b\"\n{}",
        b"\"\xC3\x28.weekly-usage.cache\"\n{}",
    ] {
        assert_eq!(GrokBotProvider::key_from_kblob_header(invalid), None);
    }
    assert_eq!(
        GrokBotProvider::kblob_payload(b"\"k\"\n{\"a\":1}\n{\"b\":2}"),
        Some(b"{\"a\":1}\n{\"b\":2}".as_slice())
    );
    assert_eq!(
        GrokBotProvider::kblob_payload(b"\"k\"\r\n{\"a\":1}"),
        Some(b"{\"a\":1}".as_slice())
    );
    assert_eq!(
        GrokBotProvider::kblob_payload(b"\"k\"\n"),
        Some(b"".as_slice())
    );
    assert_eq!(GrokBotProvider::kblob_payload(b"\"k\""), None);

    let kblob_doc = |key: &str, line_ending: &str, body: &str| -> Vec<u8> {
        format!("\"{key}\"{line_ending}{body}").into_bytes()
    };

    // 2. Grok Bot 1.15.0+ `.kblob` (schemaVersion 3) beats older legacy `.blob`, and handles CRLF.
    let support = "/home/tester/grok-bot-kblob";
    let persistence = format!("{support}/sand-client-persistence");
    let legacy_blob = format!(
        "{persistence}/{}.blob",
        encode_base32_lower(user_key.as_bytes())
    );
    let mut bot_acc = AgentAccount::new("Grok Bot", ProviderKind::GrokBot);
    bot_acc
        .settings
        .insert(ProviderSettingKey::SUPPORT_PATH.into(), support.into());

    let files = Arc::new(InMemoryFileAccess::new());
    files.insert_with_mtime(
        &legacy_blob,
        br#"{"schemaVersion":2,"value":{"kind":"present","reading":{"readAtMs":1797950000000,"usage":{"percentUsed":80,"nextResetMs":1798589999944,"grokPlanLabel":"Legacy Plan"}}}}"#.to_vec(),
        now - chrono::Duration::hours(2),
    );
    files.insert_with_mtime(
        format!("{persistence}/fixture_v3_hash.kblob"),
        kblob_doc(
            user_key,
            "\r\n",
            r#"{"schemaVersion":3,"value":{"kind":"present","reading":{"readAtMs":1798045490375,"usage":{"percentUsed":3.3369447453954497,"nextResetMs":1798589999944,"grokPlanLabel":"Grok Bot Plan"}}}}"#,
        ),
        now - chrono::Duration::minutes(5),
    );
    let env = make_env(
        Arc::new(FakeHttpClient::new()),
        Arc::new(FakeSecretStore::new()),
        files,
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    let reading = GrokBotProvider.fetch_usage(&bot_acc, &env).await.unwrap();
    assert_eq!(reading.source, SnapshotSource::LocalCache);
    assert_eq!(reading.plan_name.as_deref(), Some("Grok Bot Plan"));
    assert!((reading.windows[0].used_fraction - 0.033369447453954497).abs() < 1e-9);
    assert!(reading.data_as_of.is_some());

    // 3. Coexistence reversed: newer `.blob` beats older `.kblob`.
    let files_rev = Arc::new(InMemoryFileAccess::new());
    files_rev.insert_with_mtime(
        format!("{persistence}/older_v3.kblob"),
        kblob_doc(
            user_key,
            "\n",
            r#"{"schemaVersion":3,"value":{"kind":"present","reading":{"usage":{"percentUsed":10,"nextResetMs":1798589999944}}}}"#,
        ),
        now - chrono::Duration::hours(4),
    );
    files_rev.insert_with_mtime(
        &legacy_blob,
        br#"{"schemaVersion":2,"value":{"kind":"present","reading":{"usage":{"percentUsed":62,"nextResetMs":1798589999944}}}}"#.to_vec(),
        now - chrono::Duration::minutes(1),
    );
    let env_rev = make_env(
        Arc::new(FakeHttpClient::new()),
        Arc::new(FakeSecretStore::new()),
        files_rev,
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    let reading_rev = GrokBotProvider
        .fetch_usage(&bot_acc, &env_rev)
        .await
        .unwrap();
    assert!((reading_rev.windows[0].used_fraction - 0.62).abs() < 1e-6);

    // 4. Deterministic tie-breaker: equal mtime -> key first, then filename when keys are equal.
    let files_tie_key = Arc::new(InMemoryFileAccess::new());
    files_tie_key.insert_with_mtime(
        &legacy_blob,
        br#"{"value":{"kind":"present","reading":{"usage":{"percentUsed":44,"nextResetMs":1798589999944}}}}"#.to_vec(),
        now,
    );
    files_tie_key.insert_with_mtime(
        format!("{persistence}/zzz_hash.kblob"),
        kblob_doc(
            other_key,
            "\n",
            r#"{"value":{"kind":"present","reading":{"usage":{"percentUsed":33,"nextResetMs":1798589999944}}}}"#,
        ),
        now,
    );
    let env_tie_key = make_env(
        Arc::new(FakeHttpClient::new()),
        Arc::new(FakeSecretStore::new()),
        files_tie_key,
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    let tie_key_reading = GrokBotProvider
        .fetch_usage(&bot_acc, &env_tie_key)
        .await
        .unwrap();
    assert!((tie_key_reading.windows[0].used_fraction - 0.33).abs() < 1e-6);

    let files_tie_name = Arc::new(InMemoryFileAccess::new());
    files_tie_name.insert_with_mtime(
        &legacy_blob,
        br#"{"value":{"kind":"present","reading":{"usage":{"percentUsed":55,"nextResetMs":1798589999944}}}}"#.to_vec(),
        now,
    );
    files_tie_name.insert_with_mtime(
        format!("{persistence}/0000_first.kblob"),
        kblob_doc(
            user_key,
            "\n",
            r#"{"value":{"kind":"present","reading":{"usage":{"percentUsed":77,"nextResetMs":1798589999944}}}}"#,
        ),
        now,
    );
    let env_tie_name = make_env(
        Arc::new(FakeHttpClient::new()),
        Arc::new(FakeSecretStore::new()),
        files_tie_name,
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    let tie_name_reading = GrokBotProvider
        .fetch_usage(&bot_acc, &env_tie_name)
        .await
        .unwrap();
    assert!((tie_name_reading.windows[0].used_fraction - 0.77).abs() < 1e-6);

    // 5. Large 160KB transcript `.kblob` + malformed siblings are ignored safely, and only bounded
    //    header reads (`<= MAX_KBLOB_HEADER_BYTES`) touch non-usage `.kblob` files.
    struct TrackingFileAccess {
        inner: InMemoryFileAccess,
        full_reads: Mutex<Vec<String>>,
        range_reads: Mutex<BTreeMap<String, usize>>,
    }
    impl FileAccess for TrackingFileAccess {
        fn exists(&self, path: &Path) -> bool {
            self.inner.exists(path)
        }
        fn read_bytes(&self, path: &Path) -> Result<Vec<u8>, std::io::Error> {
            if let Some(name) = path.file_name().and_then(|n| n.to_str()) {
                self.full_reads.lock().unwrap().push(name.to_string());
            }
            self.inner.read_bytes(path)
        }
        fn file_size(&self, path: &Path) -> Option<u64> {
            self.inner.file_size(path)
        }
        fn read_range(
            &self,
            path: &Path,
            offset: u64,
            max_len: usize,
        ) -> Result<Vec<u8>, std::io::Error> {
            if let Some(name) = path.file_name().and_then(|n| n.to_str()) {
                self.range_reads
                    .lock()
                    .unwrap()
                    .insert(name.to_string(), max_len);
            }
            self.inner.read_range(path, offset, max_len)
        }
        fn list_dir(&self, path: &Path) -> Result<Vec<PathBuf>, std::io::Error> {
            self.inner.list_dir(path)
        }
        fn modified_time(&self, path: &Path) -> Option<DateTime<Utc>> {
            self.inner.modified_time(path)
        }
        fn canonicalize(&self, path: &Path) -> Option<PathBuf> {
            self.inner.canonicalize(path)
        }
    }

    let inner = InMemoryFileAccess::new();
    let huge_body = format!("{{\"transcript\":\"{}\"}}", "x".repeat(160_000));
    inner.insert_with_mtime(
        format!("{persistence}/huge_transcript.kblob"),
        kblob_doc(
            "sand.client.slice.account.grok%7Cuser_test123.conversation.cache",
            "\n",
            &huge_body,
        ),
        now,
    );
    inner.insert_with_mtime(format!("{persistence}/empty.kblob"), Vec::new(), now);
    inner.insert_with_mtime(
        format!("{persistence}/no_newline.kblob"),
        format!("\"{user_key}\"").into_bytes(),
        now,
    );
    inner.insert_with_mtime(
        format!("{persistence}/invalid_utf8.kblob"),
        b"\"\xC3\x28.weekly-usage.cache\"\n{}".to_vec(),
        now,
    );
    inner.insert_with_mtime(
        format!("{persistence}/malformed_header.kblob"),
        b"not-json.weekly-usage.cache\n{}".to_vec(),
        now,
    );
    inner.insert_with_mtime(
        format!("{persistence}/oversized_line.kblob"),
        format!(
            "\"{}\"",
            "a".repeat(GrokBotProvider::MAX_KBLOB_HEADER_BYTES + 256)
        )
        .into_bytes(),
        now,
    );
    inner.insert_with_mtime(
        format!("{persistence}/valid_usage.kblob"),
        kblob_doc(
            user_key,
            "\n",
            r#"{"schemaVersion":3,"value":{"kind":"present","reading":{"usage":{"percentUsed":29,"nextResetMs":1798589999944,"grokPlanLabel":"Grok Bot Plan","accessToken":"FAKE-GROKBOT-SECRET"}}}}"#,
        ),
        now - chrono::Duration::minutes(10),
    );

    let tracked = Arc::new(TrackingFileAccess {
        inner,
        full_reads: Mutex::new(Vec::new()),
        range_reads: Mutex::new(BTreeMap::new()),
    });
    let mut env_tracked = make_env(
        Arc::new(FakeHttpClient::new()),
        Arc::new(FakeSecretStore::new()),
        Arc::new(InMemoryFileAccess::new()),
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    env_tracked.files = tracked.clone();
    let guarded = GrokBotProvider
        .fetch_usage(&bot_acc, &env_tracked)
        .await
        .unwrap();
    assert!((guarded.windows[0].used_fraction - 0.29).abs() < 1e-6);
    assert!(!format!("{guarded:?}").contains("FAKE-GROKBOT-SECRET"));
    let full_reads = tracked.full_reads.lock().unwrap().clone();
    assert_eq!(full_reads, vec!["valid_usage.kblob".to_string()]);
    assert_eq!(
        tracked
            .range_reads
            .lock()
            .unwrap()
            .get("huge_transcript.kblob"),
        Some(&GrokBotProvider::MAX_KBLOB_HEADER_BYTES)
    );

    // 6. Absent kind & malformed payload in a valid-key `.kblob` return clean errors without leaking secrets.
    let secret_key = "sand.client.slice.account.grok%7CFAKE-GROKBOT-SECRET.weekly-usage.cache";
    let files_absent = Arc::new(InMemoryFileAccess::new());
    files_absent.insert_with_mtime(
        format!("{persistence}/absent.kblob"),
        kblob_doc(
            secret_key,
            "\n",
            r#"{"schemaVersion":3,"value":{"kind":"absent","accessToken":"FAKE-GROKBOT-SECRET"}}"#,
        ),
        now,
    );
    let env_absent = make_env(
        Arc::new(FakeHttpClient::new()),
        Arc::new(FakeSecretStore::new()),
        files_absent,
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    let err_absent = GrokBotProvider
        .fetch_usage(&bot_acc, &env_absent)
        .await
        .unwrap_err();
    assert!(matches!(err_absent, ProviderError::Unavailable(_)));
    assert!(!format!("{err_absent:?}").contains("FAKE-GROKBOT-SECRET"));

    let files_bad = Arc::new(InMemoryFileAccess::new());
    files_bad.insert_with_mtime(
        format!("{persistence}/broken_body.kblob"),
        kblob_doc(
            secret_key,
            "\n",
            r#"{"schemaVersion":3,"value":{"kind":"present","accessToken":"FAKE-GROKBOT-SECRET""#,
        ),
        now,
    );
    let env_bad = make_env(
        Arc::new(FakeHttpClient::new()),
        Arc::new(FakeSecretStore::new()),
        files_bad,
        Arc::new(FakeProcessRunner::new()),
        now,
    );
    let err_bad = GrokBotProvider
        .fetch_usage(&bot_acc, &env_bad)
        .await
        .unwrap_err();
    assert!(matches!(err_bad, ProviderError::InvalidResponse(_)));
    assert!(!format!("{err_bad:?}").contains("FAKE-GROKBOT-SECRET"));
}

#[tokio::test]
async fn claude_code_does_not_retry_duplicate_401_after_preflight_renewal() {
    use std::path::{Path, PathBuf};
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::time::Duration;

    struct RenewingRunner {
        secrets: Arc<FakeSecretStore>,
        calls: AtomicUsize,
    }

    #[async_trait::async_trait]
    impl cupo_providers::ProcessRunner for RenewingRunner {
        fn locate(&self, tool_name: &str) -> Option<PathBuf> {
            (tool_name == "claude").then(|| PathBuf::from("/usr/bin/claude"))
        }

        async fn run(
            &self,
            _executable: &Path,
            _args: &[&str],
            _env_overrides: &[(&str, &str)],
            _timeout: Duration,
        ) -> Result<cupo_providers::ProcessOutput, ProviderError> {
            self.calls.fetch_add(1, Ordering::SeqCst);
            // Simulate `claude -p /usage` refreshing credentials in keychain.
            self.secrets.insert(
                ClaudeCodeProvider::DEFAULT_KEYCHAIN_SERVICE,
                None,
                r#"{"claudeAiOauth":{"accessToken":"sk-ant-renewed","expiresAt":4102444800000}}"#,
            );
            Ok(cupo_providers::ProcessOutput {
                exit_code: 0,
                stdout: b"{}".to_vec(),
                stderr: Vec::new(),
            })
        }

        async fn converse(
            &self,
            _executable: &Path,
            _args: &[&str],
            _env_overrides: &[(&str, &str)],
            _stdin_lines: &[String],
            _timeout: Duration,
            _is_complete: Box<dyn for<'a> Fn(&'a str) -> bool + Send + Sync>,
        ) -> Result<Vec<String>, ProviderError> {
            Ok(Vec::new())
        }
    }

    let now = Utc.with_ymd_and_hms(2026, 10, 12, 15, 0, 0).unwrap();
    let http = Arc::new(FakeHttpClient::new());
    // Usage call with the freshly renewed token returns 401 -> must NOT retry a duplicate request.
    http.enqueue(Ok(HttpResponse {
        status: 401,
        headers: BTreeMap::new(),
        body: b"{}".to_vec(),
    }));
    http.enqueue(Ok(HttpResponse {
        status: 401,
        headers: BTreeMap::new(),
        body: b"{}".to_vec(),
    }));

    let secrets = Arc::new(FakeSecretStore::new());
    // expiresAt is in the past (2020) so pre-flight renewal triggers.
    secrets.insert(
        ClaudeCodeProvider::DEFAULT_KEYCHAIN_SERVICE,
        None,
        r#"{"claudeAiOauth":{"accessToken":"sk-ant-expired","expiresAt":1577836800000}}"#,
    );
    let runner = Arc::new(RenewingRunner {
        secrets: secrets.clone(),
        calls: AtomicUsize::new(0),
    });

    let env = ProviderEnv {
        http: http.clone(),
        secrets,
        files: Arc::new(InMemoryFileAccess::new()),
        processes: runner.clone(),
        clock: Arc::new(FixedClock(now)),
        home_dir: PathBuf::from("/Users/tester"),
        user_agent: "Cupo/1.0".into(),
        env_vars: BTreeMap::new(),
    };
    let acc = AgentAccount::new("Claude", ProviderKind::ClaudeCode);
    let err = ClaudeCodeProvider
        .fetch_usage(&acc, &env)
        .await
        .unwrap_err();
    assert!(matches!(err, ProviderError::NeedsAuthentication(_)));
    assert_eq!(runner.calls.load(Ordering::SeqCst), 1);
    // Exactly 1 HTTP usage request (no duplicate 401 retry after pre-flight renewal).
    assert_eq!(http.recorded_requests().len(), 1);
}

#[tokio::test]
async fn opencode_openrouter_key_supports_last_assignment_comments_and_auth_json_fallback() {
    let tmp = TempDir::new().unwrap();
    let db_path = tmp.path().join("opencode.db");
    let now = Utc.with_ymd_and_hms(2026, 10, 12, 15, 0, 0).unwrap();
    let msg_ts = (now - chrono::Duration::minutes(30)).timestamp_millis();

    let conn = Connection::open(&db_path).unwrap();
    conn.execute_batch(
        "CREATE TABLE session_message (time_created INTEGER, type TEXT, data TEXT);",
    )
    .unwrap();
    conn.execute(
        "INSERT INTO session_message VALUES (?1, 'assistant', ?2)",
        rusqlite::params![
            msg_ts,
            r#"{"model":{"providerID":"openrouter","id":"qwen"},"tokens":{"input":1000,"output":500,"cache":{"read":0,"write":0}},"cost":0.01}"#
        ],
    )
    .unwrap();
    drop(conn);

    // keys.env with earlier key overridden by later export with inline comment
    let keys_dir = tmp.path().join(".config").join("opencode");
    std::fs::create_dir_all(&keys_dir).unwrap();
    std::fs::write(
        keys_dir.join("keys.env"),
        "OPENROUTER_API_KEY=OLD-KEY\nexport OPENROUTER_API_KEY=NEW-KEY # trailing comment\n",
    )
    .unwrap();

    let http = Arc::new(FakeHttpClient::new());
    http.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body: br#"{"data":{"label":"or-new","limit":10,"limit_remaining":8,"is_free_tier":false}}"#
            .to_vec(),
    }));

    let mut acc = AgentAccount::new("OpenCode", ProviderKind::OpenCode);
    acc.settings.insert(
        ProviderSettingKey::DATABASE_PATH.to_string(),
        db_path.to_string_lossy().to_string(),
    );

    let env = ProviderEnv {
        http: http.clone(),
        secrets: Arc::new(FakeSecretStore::new()),
        files: Arc::new(cupo_providers::OsFileAccess),
        processes: Arc::new(FakeProcessRunner::new()),
        clock: Arc::new(FixedClock(now)),
        home_dir: tmp.path().to_path_buf(),
        user_agent: "Cupo/1.0".into(),
        env_vars: BTreeMap::new(),
    };
    let _ = OpenCodeProvider.fetch_usage(&acc, &env).await.unwrap();
    let auth_hdr = http.recorded_requests()[0]
        .headers
        .iter()
        .find(|(k, _)| k.eq_ignore_ascii_case("authorization"))
        .map(|(_, v)| v.clone());
    assert_eq!(auth_hdr.as_deref(), Some("Bearer NEW-KEY"));

    // Empty last assignment clears keys.env and falls back to auth.json
    std::fs::write(
        keys_dir.join("keys.env"),
        "OPENROUTER_API_KEY=STALE\nOPENROUTER_API_KEY=\n",
    )
    .unwrap();
    let auth_dir = tmp.path().join(".local").join("share").join("opencode");
    std::fs::create_dir_all(&auth_dir).unwrap();
    std::fs::write(
        auth_dir.join("auth.json"),
        r#"{"openrouter":{"type":"api","key":"AUTH-JSON-KEY"}}"#,
    )
    .unwrap();

    let http2 = Arc::new(FakeHttpClient::new());
    http2.enqueue(Ok(HttpResponse {
        status: 200,
        headers: BTreeMap::new(),
        body:
            br#"{"data":{"label":"or-auth","limit":10,"limit_remaining":9,"is_free_tier":false}}"#
                .to_vec(),
    }));
    let env2 = ProviderEnv {
        http: http2.clone(),
        ..env
    };
    let _ = OpenCodeProvider.fetch_usage(&acc, &env2).await.unwrap();
    let auth_hdr2 = http2.recorded_requests()[0]
        .headers
        .iter()
        .find(|(k, _)| k.eq_ignore_ascii_case("authorization"))
        .map(|(_, v)| v.clone());
    assert_eq!(auth_hdr2.as_deref(), Some("Bearer AUTH-JSON-KEY"));
}

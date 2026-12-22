//! Full Schema-1 Conformance Suite: verifies ALL 30 definitions in `providers/definitions/*.json`
//! against ALL 30 directories (251 cases) in `providers/conformance/<id>/*.json` through the
//! production `DeclarativeProvider`, plus security hardening tests.

use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use chrono::{DateTime, Utc};
use serde_json::Value;

use cupo_core::catalog::{ProviderCatalog, ProviderSettingKey};
use cupo_core::models::{AgentAccount, ProviderError, ProviderKind, WindowKind};
use cupo_providers::declarative::{DeclarativeDefinition, DeclarativeProvider, SHIPPED_SPECS};
use cupo_providers::env::fakes::{
    FakeHttpClient, FakeProcessRunner, FakeSecretStore, FixedClock, InMemoryFileAccess,
};
use cupo_providers::env::{HttpResponse, ProviderEnv};
use cupo_providers::{LiveProviders, UsageProvider};

const FIXTURE_SECRET: &str = "declarative-fixture-secret-do-not-log";

fn repo_root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .expect("crates")
        .parent()
        .expect("desktop")
        .parent()
        .expect("repo root")
        .to_path_buf()
}

struct FixtureResponse {
    status: u16,
    headers: BTreeMap<String, String>,
    body: Vec<u8>,
    transport_error: bool,
}

struct ExpectedRequest {
    method: String,
    url: String,
    headers: BTreeMap<String, String>,
    body: Option<String>,
}

struct ExpectedWindow {
    id: String,
    title: String,
    kind: Option<String>,
    used_fraction: f64,
    resets_at: Option<DateTime<Utc>>,
    duration_seconds: Option<i64>,
    note: Option<String>,
    group: Option<String>,
}

struct ExpectedFact {
    label: String,
    value: String,
}

enum Expect {
    Error {
        name: String,
        retry_after_seconds: Option<f64>,
    },
    Reading {
        plan: Option<Option<String>>,
        windows: Option<Vec<ExpectedWindow>>,
        facts: Option<Vec<ExpectedFact>>,
    },
}

struct ConformanceFixture {
    now: DateTime<Utc>,
    settings: BTreeMap<String, String>,
    responses: BTreeMap<String, FixtureResponse>,
    expect: Expect,
    expect_requests: Option<Vec<ExpectedRequest>>,
}

fn canonical_json_string(v: &Value) -> String {
    fn sort(v: &Value) -> Value {
        match v {
            Value::Object(map) => {
                let mut pairs: Vec<(&String, Value)> =
                    map.iter().map(|(k, val)| (k, sort(val))).collect();
                pairs.sort_by(|a, b| a.0.cmp(b.0));
                let mut out = serde_json::Map::new();
                for (k, val) in pairs {
                    out.insert(k.clone(), val);
                }
                Value::Object(out)
            }
            Value::Array(arr) => Value::Array(arr.iter().map(sort).collect()),
            other => other.clone(),
        }
    }
    serde_json::to_string(&sort(v)).expect("serialize fixture json")
}

fn parse_fixture(path: &Path) -> ConformanceFixture {
    let bytes = fs::read(path).unwrap_or_else(|e| panic!("read {}: {e}", path.display()));
    let root: Value =
        serde_json::from_slice(&bytes).unwrap_or_else(|e| panic!("parse {}: {e}", path.display()));
    let obj = root.as_object().expect("fixture root object");

    let now_str = obj["now"].as_str().expect("fixture now");
    let now = DateTime::parse_from_rfc3339(now_str)
        .expect("fixture now rfc3339")
        .with_timezone(&Utc);

    let mut settings = BTreeMap::new();
    if let Some(map) = obj.get("settings").and_then(Value::as_object) {
        for (k, v) in map {
            settings.insert(k.clone(), v.as_str().expect("setting string").to_string());
        }
    }

    let mut responses = BTreeMap::new();
    for (id, raw) in obj["responses"].as_object().expect("responses map") {
        let r = raw.as_object().expect("response obj");
        if r.get("transportError").and_then(Value::as_bool) == Some(true) {
            responses.insert(
                id.clone(),
                FixtureResponse {
                    status: 0,
                    headers: BTreeMap::new(),
                    body: Vec::new(),
                    transport_error: true,
                },
            );
            continue;
        }
        let status = r["status"].as_u64().expect("status") as u16;
        let mut headers = BTreeMap::new();
        if let Some(hmap) = r.get("headers").and_then(Value::as_object) {
            for (k, v) in hmap {
                headers.insert(
                    k.to_ascii_lowercase(),
                    v.as_str().expect("header value").to_string(),
                );
            }
        }
        let body = if let Some(b) = r.get("body") {
            canonical_json_string(b).into_bytes()
        } else if let Some(txt) = r.get("bodyText").and_then(Value::as_str) {
            txt.as_bytes().to_vec()
        } else {
            Vec::new()
        };
        responses.insert(
            id.clone(),
            FixtureResponse {
                status,
                headers,
                body,
                transport_error: false,
            },
        );
    }

    let exp = obj["expect"].as_object().expect("expect obj");
    let expect = if let Some(err_name) = exp.get("error").and_then(Value::as_str) {
        Expect::Error {
            name: err_name.to_string(),
            retry_after_seconds: exp.get("retryAfterSeconds").and_then(Value::as_f64),
        }
    } else {
        let plan = exp.get("plan").map(|v| {
            if v.is_null() {
                None
            } else {
                Some(v.as_str().expect("plan string").to_string())
            }
        });
        let windows = exp.get("windows").map(|wval| {
            wval.as_array()
                .expect("windows array")
                .iter()
                .map(|w| {
                    let wo = w.as_object().expect("window obj");
                    ExpectedWindow {
                        id: wo["id"].as_str().expect("win id").to_string(),
                        title: wo["title"].as_str().expect("win title").to_string(),
                        kind: wo
                            .get("kind")
                            .and_then(Value::as_str)
                            .map(str::to_string),
                        used_fraction: wo["usedFraction"].as_f64().expect("usedFraction"),
                        resets_at: wo.get("resetsAt").and_then(Value::as_str).map(|s| {
                            DateTime::parse_from_rfc3339(s)
                                .expect("resetsAt rfc3339")
                                .with_timezone(&Utc)
                        }),
                        duration_seconds: wo.get("durationSeconds").and_then(Value::as_i64),
                        note: wo
                            .get("note")
                            .and_then(Value::as_str)
                            .map(str::to_string),
                        group: wo
                            .get("group")
                            .and_then(Value::as_str)
                            .map(str::to_string),
                    }
                })
                .collect()
        });
        let facts = exp.get("facts").map(|fval| {
            fval.as_array()
                .expect("facts array")
                .iter()
                .map(|f| {
                    let fo = f.as_object().expect("fact obj");
                    ExpectedFact {
                        label: fo["label"].as_str().expect("fact label").to_string(),
                        value: fo["value"].as_str().expect("fact value").to_string(),
                    }
                })
                .collect()
        });
        Expect::Reading {
            plan,
            windows,
            facts,
        }
    };

    let expect_requests = obj
        .get("expectRequests")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .map(|r| {
                    let ro = r.as_object().expect("expectRequest obj");
                    let mut headers = BTreeMap::new();
                    if let Some(hm) = ro.get("headers").and_then(Value::as_object) {
                        for (k, v) in hm {
                            headers.insert(k.clone(), v.as_str().expect("hdr").to_string());
                        }
                    }
                    let body = ro.get("body").and_then(|b| {
                        if b.is_null() {
                            None
                        } else if let Some(s) = b.as_str() {
                            Some(s.to_string())
                        } else {
                            Some(canonical_json_string(b))
                        }
                    });
                    ExpectedRequest {
                        method: ro["method"].as_str().expect("method").to_string(),
                        url: ro["url"].as_str().expect("url").to_string(),
                        headers,
                        body,
                    }
                })
                .collect()
        });

    ConformanceFixture {
        now,
        settings,
        responses,
        expect,
        expect_requests,
    }
}

fn map_window_kind(name: &str) -> WindowKind {
    match name {
        "fiveHour" => WindowKind::FiveHour,
        "daily" => WindowKind::Daily,
        "weekly" => WindowKind::Weekly,
        "monthly" => WindowKind::Monthly,
        _ => WindowKind::Custom,
    }
}

async fn run_conformance_for_id(definition_id: &str) -> usize {
    let spec = SHIPPED_SPECS
        .iter()
        .find(|s| s.definition_id == definition_id)
        .unwrap_or_else(|| panic!("unknown shipped spec {definition_id}"));
    let provider = DeclarativeProvider::from_spec(spec)
        .unwrap_or_else(|e| panic!("failed parsing {}: {e}", spec.definition_id));
    let dir = repo_root()
        .join("providers")
        .join("conformance")
        .join(spec.definition_id);
    let mut fixture_paths: Vec<PathBuf> = fs::read_dir(&dir)
        .unwrap_or_else(|e| panic!("missing conformance dir {}: {e}", dir.display()))
        .filter_map(Result::ok)
        .map(|e| e.path())
        .filter(|p| p.extension().and_then(|e| e.to_str()) == Some("json"))
        .collect();
    fixture_paths.sort();
    assert!(
        !fixture_paths.is_empty(),
        "no conformance fixtures found for {}",
        spec.definition_id
    );

    let mut saw_expect_requests = false;
    let mut count = 0usize;

    for path in &fixture_paths {
        count += 1;
        let case_name = format!(
            "{}/{}",
            spec.definition_id,
            path.file_name().unwrap().to_string_lossy()
        );
        let fixture = parse_fixture(path);

        let mut account = AgentAccount::new("Fixture", spec.kind);
        account.settings = fixture.settings.clone();
        account
            .settings
            .entry(ProviderSettingKey::KEYCHAIN_SERVICE.to_string())
            .or_insert_with(|| spec.default_keychain_service.to_string());

        let http = Arc::new(FakeHttpClient::new());
        for req in &provider.definition.requests {
            if let Some(resp) = fixture.responses.get(&req.id) {
                if resp.transport_error {
                    http.enqueue(Err(ProviderError::Network(
                        "Synthetic transport failure.".into(),
                    )));
                } else {
                    http.enqueue(Ok(HttpResponse {
                        status: resp.status,
                        headers: resp.headers.clone(),
                        body: resp.body.clone(),
                    }));
                }
            }
        }

        let secrets = Arc::new(FakeSecretStore::new());
        secrets.insert(spec.default_keychain_service, None, FIXTURE_SECRET);

        let env = ProviderEnv {
            http: http.clone(),
            secrets,
            files: Arc::new(InMemoryFileAccess::new()),
            processes: Arc::new(FakeProcessRunner::new()),
            clock: Arc::new(FixedClock(fixture.now)),
            home_dir: PathBuf::from("/tmp/cupo-test-home"),
            user_agent: "Cupo/1.0".to_string(),
            env_vars: BTreeMap::new(),
        };

        let outcome = provider.fetch_usage(&account, &env).await;

        match (&fixture.expect, &outcome) {
            (
                Expect::Error {
                    name,
                    retry_after_seconds,
                },
                Err(actual_err),
            ) => {
                assert_eq!(
                    actual_err.case_name(),
                    name.as_str(),
                    "{case_name}: expected error {name}, got {actual_err:?}"
                );
                if let Some(exp_ra) = retry_after_seconds {
                    if let ProviderError::RateLimited { retry_after } = actual_err {
                        let actual_ra = retry_after
                            .unwrap_or_else(|| panic!("{case_name}: expected retryAfterSeconds"));
                        assert!(
                            (actual_ra - exp_ra).abs() < 0.001,
                            "{case_name}: retryAfter expected {exp_ra}, got {actual_ra}"
                        );
                    } else {
                        panic!("{case_name}: expected RateLimited, got {actual_err:?}");
                    }
                }
            }
            (
                Expect::Reading {
                    plan,
                    windows,
                    facts,
                },
                Ok(reading),
            ) => {
                if let Some(expected_plan) = plan {
                    assert_eq!(
                        &reading.plan_name, expected_plan,
                        "{case_name}: plan mismatch"
                    );
                }
                if let Some(expected_windows) = windows {
                    assert_eq!(
                        reading.windows.len(),
                        expected_windows.len(),
                        "{case_name}: window count mismatch (got {:?})",
                        reading.windows
                    );
                    for (actual, exp) in reading.windows.iter().zip(expected_windows.iter()) {
                        assert_eq!(actual.id, exp.id, "{case_name}: window id");
                        assert_eq!(actual.title, exp.title, "{case_name}: window title");
                        if let Some(k) = &exp.kind {
                            assert_eq!(
                                actual.kind,
                                map_window_kind(k),
                                "{case_name}: window kind {}",
                                exp.id
                            );
                        }
                        assert!(
                            (actual.used_fraction - exp.used_fraction).abs() < 1e-9,
                            "{case_name}: usedFraction {} expected {}, got {}",
                            exp.id,
                            exp.used_fraction,
                            actual.used_fraction
                        );
                        assert_eq!(
                            actual.resets_at, exp.resets_at,
                            "{case_name}: resetsAt {}",
                            exp.id
                        );
                        assert_eq!(
                            actual.duration.map(|d| d.round() as i64),
                            exp.duration_seconds,
                            "{case_name}: durationSeconds {}",
                            exp.id
                        );
                        assert_eq!(actual.note, exp.note, "{case_name}: note {}", exp.id);
                        if let Some(grp) = &exp.group {
                            assert_eq!(
                                actual.group.as_deref(),
                                Some(grp.as_str()),
                                "{case_name}: group {}",
                                exp.id
                            );
                        }
                    }
                }
                if let Some(expected_facts) = facts {
                    assert_eq!(
                        reading.facts.len(),
                        expected_facts.len(),
                        "{case_name}: fact count mismatch (got {:?})",
                        reading.facts
                    );
                    for (actual, exp) in reading.facts.iter().zip(expected_facts.iter()) {
                        assert_eq!(actual.label, exp.label, "{case_name}: fact label");
                        assert_eq!(
                            actual.value, exp.value,
                            "{case_name}: fact value for '{}'",
                            exp.label
                        );
                    }
                }
            }
            _ => {
                panic!("{case_name}: wrong outcome kind, got {outcome:?}");
            }
        }

        let sent = http.recorded_requests();
        for req in &sent {
            assert!(
                !req.url.contains(FIXTURE_SECRET),
                "{case_name}: secret leaked into URL!"
            );
        }

        if let Some(exp_reqs) = &fixture.expect_requests {
            saw_expect_requests = true;
            assert_eq!(
                sent.len(),
                exp_reqs.len(),
                "{case_name}: expectRequests count"
            );
            for (actual, exp) in sent.iter().zip(exp_reqs.iter()) {
                assert_eq!(actual.method, exp.method, "{case_name}: method");
                assert_eq!(actual.url, exp.url, "{case_name}: url");
                let redacted_headers: BTreeMap<String, String> = actual
                    .headers
                    .iter()
                    .map(|(k, v)| (k.clone(), v.replace(FIXTURE_SECRET, "<secret>")))
                    .collect();
                assert_eq!(redacted_headers, exp.headers, "{case_name}: headers");
                let actual_body = actual
                    .body
                    .as_ref()
                    .map(|b| String::from_utf8_lossy(b).to_string());
                assert_eq!(actual_body, exp.body, "{case_name}: body");
            }
        }
    }

    assert!(
        saw_expect_requests,
        "{} must have at least one expectRequests fixture",
        spec.definition_id
    );
    count
}

macro_rules! conformance_suite {
    ($fn_name:ident, $id:literal) => {
        #[tokio::test]
        async fn $fn_name() {
            let count = run_conformance_for_id($id).await;
            assert!(count >= 4, "{} should have at least 4 fixtures", $id);
        }
    };
}

conformance_suite!(conformance_01_anthropic_cost_report, "anthropic-cost-report");
conformance_suite!(conformance_02_cartesia, "cartesia");
conformance_suite!(conformance_03_deepgram, "deepgram");
conformance_suite!(conformance_04_deepinfra, "deepinfra");
conformance_suite!(conformance_05_deepl_free, "deepl-free");
conformance_suite!(conformance_06_deepl_pro, "deepl-pro");
conformance_suite!(conformance_07_deepseek, "deepseek");
conformance_suite!(conformance_08_elevenlabs, "elevenlabs");
conformance_suite!(conformance_09_featherless_credits, "featherless-credits");
conformance_suite!(conformance_10_hyperbolic, "hyperbolic");
conformance_suite!(conformance_11_linkup, "linkup");
conformance_suite!(conformance_12_mistral_spend_limit, "mistral-spend-limit");
conformance_suite!(conformance_13_moonshot_cn, "moonshot-cn");
conformance_suite!(conformance_14_moonshot, "moonshot");
conformance_suite!(conformance_15_novita, "novita");
conformance_suite!(conformance_16_openrouter_credits, "openrouter-credits");
conformance_suite!(conformance_17_openrouter, "openrouter");
conformance_suite!(conformance_18_poe, "poe");
conformance_suite!(conformance_19_requesty, "requesty");
conformance_suite!(conformance_20_resemble_ai, "resemble-ai");
conformance_suite!(conformance_21_rev_ai, "rev-ai");
conformance_suite!(conformance_22_siliconflow, "siliconflow");
conformance_suite!(conformance_23_stepfun, "stepfun");
conformance_suite!(conformance_24_synthetic, "synthetic");
conformance_suite!(conformance_25_tavily, "tavily");
conformance_suite!(conformance_26_venice, "venice");
conformance_suite!(conformance_27_vercel_ai_gateway, "vercel-ai-gateway");
conformance_suite!(conformance_28_xai_prepaid_balance, "xai-prepaid-balance");
conformance_suite!(conformance_29_zai, "zai");
conformance_suite!(conformance_30_zhipu_bigmodel, "zhipu-bigmodel");

#[tokio::test]
async fn all_30_declarative_definitions_total_fixture_count_matches_repo() {
    assert_eq!(SHIPPED_SPECS.len(), 30);
    let mut total = 0usize;
    for spec in SHIPPED_SPECS {
        total += run_conformance_for_id(spec.definition_id).await;
    }
    assert_eq!(total, 251, "expected all 251 conformance fixtures across 30 providers");
}

#[tokio::test]
async fn declarative_refuses_redirects_and_percent_encodes_traversal_and_redacts_secret_debug() {
    use cupo_providers::SecretString;

    let sec = SecretString::new("sk-ant-super-secret-token");
    assert_eq!(format!("{sec:?}"), "SecretString([REDACTED])");
    assert_eq!(format!("{sec}"), "[REDACTED]");

    // 302 redirect returns InvalidResponse (never followed).
    let spec = SHIPPED_SPECS
        .iter()
        .find(|s| s.definition_id == "xai-prepaid-balance")
        .unwrap();
    let provider = DeclarativeProvider::from_spec(spec).unwrap();
    let http = Arc::new(FakeHttpClient::new());
    http.enqueue(Ok(HttpResponse {
        status: 302,
        headers: BTreeMap::from([("location".into(), "https://evil.example/steal".into())]),
        body: vec![],
    }));
    let secrets = Arc::new(FakeSecretStore::new());
    secrets.insert(spec.default_keychain_service, None, FIXTURE_SECRET);
    let env = ProviderEnv {
        http: http.clone(),
        secrets,
        files: Arc::new(InMemoryFileAccess::new()),
        processes: Arc::new(FakeProcessRunner::new()),
        clock: Arc::new(FixedClock(Utc::now())),
        home_dir: PathBuf::from("/tmp/home"),
        user_agent: "Cupo/1.0".into(),
        env_vars: BTreeMap::new(),
    };
    let mut acc = AgentAccount::new("xAI", spec.kind);
    acc.settings
        .insert("teamId".into(), "../admin?leak=1".into());
    let err = provider.fetch_usage(&acc, &env).await.unwrap_err();
    assert_eq!(err.case_name(), "invalidResponse");
    // Path traversal `..` and `?` must be percent-encoded!
    let sent = http.recorded_requests();
    assert_eq!(sent.len(), 1);
    assert!(sent[0].url.contains("%2E%2E%2Fadmin%3Fleak%3D1"));
    assert!(!sent[0].url.contains("../"));
}

#[test]
fn all_44_providers_are_registered_and_cataloged() {
    let registry = LiveProviders::registry();
    assert_eq!(registry.kinds().len(), 44);
    for &kind in ProviderKind::ALL {
        assert!(
            registry.provider(kind).is_some(),
            "missing registered provider for {kind}"
        );
        let desc = ProviderCatalog::descriptor(kind);
        assert_eq!(desc.kind, kind);
    }
}

#[test]
fn declarative_schema_rejects_secret_in_url_and_non_https_and_unknown_keys() {
    let base = SHIPPED_SPECS[0].definition_json;
    let mut val: Value = serde_json::from_str(base).unwrap();

    // 1. Secret in URL must be rejected.
    let mut secret_in_url = val.clone();
    secret_in_url["requests"][0]["url"] =
        Value::String("https://api.synthetic.new/v2/quotas?key={{secret}}".into());
    assert!(DeclarativeDefinition::parse_value(&secret_in_url).is_err());

    // 2. Placeholder in host must be rejected (SSRF guard).
    let mut host_placeholder = val.clone();
    host_placeholder["requests"][0]["url"] =
        Value::String("https://{{setting:host}}/v2/quotas".into());
    assert!(DeclarativeDefinition::parse_value(&host_placeholder).is_err());

    // 3. HTTP URL without selfHosted must be rejected.
    let mut plain_http = val.clone();
    plain_http["requests"][0]["url"] =
        Value::String("http://api.synthetic.new/v2/quotas".into());
    assert!(DeclarativeDefinition::parse_value(&plain_http).is_err());

    // 4. Unknown root key must be rejected.
    val["unexpectedKey"] = Value::Bool(true);
    assert!(DeclarativeDefinition::parse_value(&val).is_err());
}

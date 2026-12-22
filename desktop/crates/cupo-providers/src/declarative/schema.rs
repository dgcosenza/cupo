//! Strict Schema-1 declarative provider definition parser.
//!
//! Rejects unknown keys, enforces HTTPS literal-host SSRF guards, and guarantees
//! `{{secret}}` may appear ONLY in HTTP header values.

use std::collections::{BTreeMap, BTreeSet};
use std::sync::OnceLock;

use regex::Regex;
use serde_json::Value;
use url::Url;

use cupo_core::models::ProviderError;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SecretSpec {
    pub label: String,
    pub environment_names: Vec<String>,
    pub help: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SettingSpec {
    pub key: String,
    pub label: String,
    pub placeholder: String,
    pub help: String,
    pub required: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CredentialsSpec {
    pub secret: SecretSpec,
    pub settings: Vec<SettingSpec>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CaptureSpec {
    pub name: String,
    pub path: String,
}

#[derive(Debug, Clone, PartialEq)]
pub struct RequestSpec {
    pub id: String,
    pub method: String,
    pub url_template: String,
    pub headers: BTreeMap<String, String>,
    pub body: Option<Value>,
    pub ok_statuses: BTreeSet<u16>,
    pub captures: Vec<CaptureSpec>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AggregateKind {
    Sum,
}

#[derive(Debug, Clone, PartialEq)]
pub enum ValueOrigin {
    Path {
        from: Option<String>,
        path: String,
        scale: Option<f64>,
        negate: bool,
        aggregate: Option<AggregateKind>,
    },
    Literal(Value),
}

#[derive(Debug, Clone, PartialEq)]
pub struct ValueSource {
    pub origin: ValueOrigin,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct KindMapSpec {
    pub path: String,
    pub from: Option<String>,
    pub map: BTreeMap<String, String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ResetFormat {
    Rfc3339,
    EpochSeconds,
    EpochMilliseconds,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ResetRule {
    NextMidnightUtc,
    StartOfNextMonthUtc,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ResetSource {
    Path {
        from: Option<String>,
        path: String,
        format: ResetFormat,
    },
    Rule(ResetRule),
}

#[derive(Debug, Clone, PartialEq)]
pub struct WindowSpec {
    pub id: String,
    pub title: String,
    pub group: Option<String>,
    pub kind: Option<String>,
    pub kind_from: Option<KindMapSpec>,
    pub period_seconds: Option<u64>,
    pub used: Option<ValueSource>,
    pub limit: Option<ValueSource>,
    pub remaining: Option<ValueSource>,
    pub percent_used: Option<ValueSource>,
    pub percent_remaining: Option<ValueSource>,
    pub fraction_used: Option<ValueSource>,
    pub fraction_remaining: Option<ValueSource>,
    pub resets_at: Option<ResetSource>,
    pub note: Option<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct FactSpec {
    pub label: String,
    pub value: ValueSource,
    pub style: String,
    pub currency: Option<ValueSource>,
    pub minus: Option<ValueSource>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlanSpec {
    pub from: Option<String>,
    pub path: String,
    pub style: String,
}

#[derive(Debug, Clone, PartialEq)]
pub struct DeclarativeDefinition {
    pub id: String,
    pub display_name: String,
    pub vendor: String,
    pub summary: String,
    pub status: String,
    pub documentation: String,
    pub fallback_symbol: String,
    pub tint_hex: String,
    pub usage_page_url: Option<String>,
    pub credentials: CredentialsSpec,
    pub requests: Vec<RequestSpec>,
    pub windows: Vec<WindowSpec>,
    pub facts: Vec<FactSpec>,
    pub plan: Option<PlanSpec>,
    pub self_hosted: bool,
}

fn invalid_def() -> ProviderError {
    ProviderError::InvalidResponse(
        "The declarative provider definition is invalid or uses unsupported syntax.".to_string(),
    )
}

impl DeclarativeDefinition {
    pub fn parse_bytes(data: &[u8]) -> Result<Self, ProviderError> {
        let root: Value = serde_json::from_slice(data).map_err(|_| invalid_def())?;
        Self::parse_value(&root)
    }

    pub fn parse_str(text: &str) -> Result<Self, ProviderError> {
        Self::parse_bytes(text.as_bytes())
    }

    pub fn parse_value(root: &Value) -> Result<Self, ProviderError> {
        let obj = check_object(
            Some(root),
            &[
                "schema",
                "id",
                "displayName",
                "vendor",
                "summary",
                "status",
                "documentation",
                "fallbackSymbol",
                "tintHex",
                "credentials",
                "requests",
                "windows",
                "facts",
            ],
            &["usagePageURL", "plan", "selfHosted"],
        )?;

        if obj.get("schema").and_then(Value::as_u64) != Some(1) {
            return Err(invalid_def());
        }

        let id = non_empty_str(obj.get("id"))?;
        if !id_regex().is_match(&id) {
            return Err(invalid_def());
        }

        let status = non_empty_str(obj.get("status"))?;
        if status != "experimental" && status != "verified" {
            return Err(invalid_def());
        }

        let self_hosted = match obj.get("selfHosted") {
            None => false,
            Some(v) => v.as_bool().ok_or_else(invalid_def)?,
        };

        let documentation = parse_https_url(obj.get("documentation"))?;
        let usage_page_url = match obj.get("usagePageURL") {
            None => None,
            Some(v) => Some(parse_https_url(Some(v))?),
        };

        let credentials = parse_credentials(obj.get("credentials"))?;
        let requests = parse_requests(obj.get("requests"), self_hosted)?;
        let windows = parse_windows(obj.get("windows"))?;
        let facts = parse_facts(obj.get("facts"))?;
        if windows.is_empty() && facts.is_empty() {
            return Err(invalid_def());
        }

        let plan = match obj.get("plan") {
            None => None,
            Some(v) => Some(parse_plan(v)?),
        };

        Ok(Self {
            id,
            display_name: non_empty_str(obj.get("displayName"))?,
            vendor: non_empty_str(obj.get("vendor"))?,
            summary: non_empty_str(obj.get("summary"))?,
            status,
            documentation,
            fallback_symbol: non_empty_str(obj.get("fallbackSymbol"))?,
            tint_hex: parse_tint_hex(obj.get("tintHex"))?,
            usage_page_url,
            credentials,
            requests,
            windows,
            facts,
            plan,
            self_hosted,
        })
    }
}

fn check_object<'a>(
    val: Option<&'a Value>,
    required: &[&str],
    optional: &[&str],
) -> Result<&'a serde_json::Map<String, Value>, ProviderError> {
    let map = val.and_then(Value::as_object).ok_or_else(invalid_def)?;
    for &req in required {
        if !map.contains_key(req) {
            return Err(invalid_def());
        }
    }
    for key in map.keys() {
        let k = key.as_str();
        if !required.contains(&k) && !optional.contains(&k) {
            return Err(invalid_def());
        }
    }
    Ok(map)
}

fn non_empty_str(val: Option<&Value>) -> Result<String, ProviderError> {
    let s = val.and_then(Value::as_str).ok_or_else(invalid_def)?;
    if s.trim().is_empty() {
        return Err(invalid_def());
    }
    Ok(s.to_string())
}

fn parse_https_url(val: Option<&Value>) -> Result<String, ProviderError> {
    let s = non_empty_str(val)?;
    let parsed = Url::parse(&s).map_err(|_| invalid_def())?;
    if parsed.scheme() != "https" || parsed.host_str().is_none_or(str::is_empty) {
        return Err(invalid_def());
    }
    Ok(s)
}

fn parse_tint_hex(val: Option<&Value>) -> Result<String, ProviderError> {
    let s = non_empty_str(val)?;
    if !tint_regex().is_match(&s) {
        return Err(invalid_def());
    }
    Ok(s)
}

fn reject_secret_str(s: &str) -> Result<(), ProviderError> {
    if s.contains("{{secret") {
        return Err(invalid_def());
    }
    Ok(())
}

fn reject_secret_value(v: &Value) -> Result<(), ProviderError> {
    match v {
        Value::String(s) => reject_secret_str(s),
        Value::Array(arr) => {
            for item in arr {
                reject_secret_value(item)?;
            }
            Ok(())
        }
        Value::Object(map) => {
            for (k, val) in map {
                reject_secret_str(k)?;
                reject_secret_value(val)?;
            }
            Ok(())
        }
        _ => Ok(()),
    }
}

fn validate_url_template(template: &str, self_hosted: bool) -> Result<(), ProviderError> {
    if self_hosted {
        if !template.starts_with("{{setting:baseURL}}") {
            return Err(invalid_def());
        }
        return Ok(());
    }
    if !template.starts_with("https://") {
        return Err(invalid_def());
    }
    let rest = &template["https://".len()..];
    let authority = rest.split(['/', '?', '#']).next().unwrap_or("");
    if authority.is_empty() || authority.contains("{{") || authority.contains("}}") {
        return Err(invalid_def());
    }
    Ok(())
}

fn validate_headers(headers: &BTreeMap<String, String>) -> Result<(), ProviderError> {
    for (name, value) in headers {
        if name.is_empty() {
            return Err(invalid_def());
        }
        reject_secret_str(name)?;
        // Only exact `{{secret}}` is allowed in header values.
        let stripped = value.replace("{{secret}}", "");
        if stripped.contains("{{secret") {
            return Err(invalid_def());
        }
    }
    Ok(())
}

fn parse_string_map(val: Option<&Value>) -> Result<BTreeMap<String, String>, ProviderError> {
    let map = val.and_then(Value::as_object).ok_or_else(invalid_def)?;
    let mut out = BTreeMap::new();
    for (k, v) in map {
        if k.is_empty() {
            return Err(invalid_def());
        }
        out.insert(k.clone(), non_empty_str(Some(v))?);
    }
    Ok(out)
}

fn parse_credentials(val: Option<&Value>) -> Result<CredentialsSpec, ProviderError> {
    let cred = check_object(val, &["secret", "settings"], &[])?;
    let sec = check_object(cred.get("secret"), &["label", "env"], &["help"])?;
    let label = non_empty_str(sec.get("label"))?;
    let env_arr = sec
        .get("env")
        .and_then(Value::as_array)
        .ok_or_else(invalid_def)?;
    let mut env_names = Vec::with_capacity(env_arr.len());
    for item in env_arr {
        let name = non_empty_str(Some(item))?;
        if !env_name_regex().is_match(&name) {
            return Err(invalid_def());
        }
        env_names.push(name);
    }
    let help = match sec.get("help") {
        None => None,
        Some(v) => Some(non_empty_str(Some(v))?),
    };

    let settings_arr = cred
        .get("settings")
        .and_then(Value::as_array)
        .ok_or_else(invalid_def)?;
    let mut settings = Vec::with_capacity(settings_arr.len());
    for item in settings_arr {
        let f = check_object(
            Some(item),
            &["key", "label", "placeholder", "help", "required"],
            &[],
        )?;
        let key = non_empty_str(f.get("key"))?;
        if !setting_key_regex().is_match(&key) {
            return Err(invalid_def());
        }
        let required = f
            .get("required")
            .and_then(Value::as_bool)
            .ok_or_else(invalid_def)?;
        settings.push(SettingSpec {
            key,
            label: non_empty_str(f.get("label"))?,
            placeholder: non_empty_str(f.get("placeholder"))?,
            help: non_empty_str(f.get("help"))?,
            required,
        });
    }

    Ok(CredentialsSpec {
        secret: SecretSpec {
            label,
            environment_names: env_names,
            help,
        },
        settings,
    })
}

fn parse_requests(
    val: Option<&Value>,
    self_hosted: bool,
) -> Result<Vec<RequestSpec>, ProviderError> {
    let arr = val.and_then(Value::as_array).ok_or_else(invalid_def)?;
    if arr.is_empty() || arr.len() > 3 {
        return Err(invalid_def());
    }
    let mut seen_ids = BTreeSet::new();
    let mut requests = Vec::with_capacity(arr.len());
    for item in arr {
        let f = check_object(
            Some(item),
            &["id", "method", "url", "headers"],
            &["body", "okStatuses", "capture"],
        )?;
        let id = non_empty_str(f.get("id"))?;
        if !seen_ids.insert(id.clone()) {
            return Err(invalid_def());
        }
        let method = non_empty_str(f.get("method"))?;
        if method != "GET" && method != "POST" {
            return Err(invalid_def());
        }
        let url_template = non_empty_str(f.get("url"))?;
        reject_secret_str(&url_template)?;
        validate_url_template(&url_template, self_hosted)?;

        let headers = parse_string_map(f.get("headers"))?;
        validate_headers(&headers)?;

        let body = match f.get("body") {
            None => None,
            Some(b) => {
                if method != "POST" {
                    return Err(invalid_def());
                }
                reject_secret_value(b)?;
                Some(b.clone())
            }
        };

        let ok_statuses = match f.get("okStatuses") {
            None => {
                let mut set = BTreeSet::new();
                set.insert(200);
                set
            }
            Some(v) => {
                let list = v.as_array().ok_or_else(invalid_def)?;
                let mut set = BTreeSet::new();
                for s in list {
                    let code = s.as_u64().ok_or_else(invalid_def)?;
                    if !(100..=599).contains(&code) {
                        return Err(invalid_def());
                    }
                    set.insert(code as u16);
                }
                set
            }
        };

        let captures = match f.get("capture") {
            None => Vec::new(),
            Some(v) => {
                let list = v.as_array().ok_or_else(invalid_def)?;
                let mut out = Vec::with_capacity(list.len());
                for c in list {
                    let cf = check_object(Some(c), &["name", "path"], &[])?;
                    let path = parse_source_path(cf.get("path"))?;
                    out.push(CaptureSpec {
                        name: non_empty_str(cf.get("name"))?,
                        path,
                    });
                }
                out
            }
        };

        requests.push(RequestSpec {
            id,
            method,
            url_template,
            headers,
            body,
            ok_statuses,
            captures,
        });
    }
    Ok(requests)
}

fn parse_windows(val: Option<&Value>) -> Result<Vec<WindowSpec>, ProviderError> {
    let arr = val.and_then(Value::as_array).ok_or_else(invalid_def)?;
    let mut windows = Vec::with_capacity(arr.len());
    for item in arr {
        let f = check_object(
            Some(item),
            &["id", "title"],
            &[
                "group",
                "kind",
                "kindFrom",
                "periodSeconds",
                "used",
                "limit",
                "remaining",
                "percentUsed",
                "percentRemaining",
                "fractionUsed",
                "fractionRemaining",
                "resetsAt",
                "note",
            ],
        )?;
        let id = non_empty_str(f.get("id"))?;
        let title = non_empty_str(f.get("title"))?;
        reject_secret_str(&id)?;
        reject_secret_str(&title)?;

        let group = match f.get("group") {
            None => None,
            Some(v) => {
                let g = non_empty_str(Some(v))?;
                reject_secret_str(&g)?;
                Some(g)
            }
        };

        let kind = match f.get("kind") {
            None => None,
            Some(v) => {
                let k = non_empty_str(Some(v))?;
                if !is_valid_window_kind(&k) {
                    return Err(invalid_def());
                }
                Some(k)
            }
        };

        let kind_from = match f.get("kindFrom") {
            None => None,
            Some(v) => {
                let kf = check_object(Some(v), &["path", "map"], &["from"])?;
                let map = parse_string_map(kf.get("map"))?;
                if !map.values().all(|k| is_valid_window_kind(k)) {
                    return Err(invalid_def());
                }
                let from = match kf.get("from") {
                    None => None,
                    Some(fv) => Some(non_empty_str(Some(fv))?),
                };
                Some(KindMapSpec {
                    path: parse_source_path(kf.get("path"))?,
                    from,
                    map,
                })
            }
        };

        let period_seconds = match f.get("periodSeconds") {
            None => None,
            Some(v) => {
                let n = v.as_u64().filter(|&n| n > 0).ok_or_else(invalid_def)?;
                Some(n)
            }
        };

        let resets_at = match f.get("resetsAt") {
            None => None,
            Some(v) => Some(parse_reset_source(v)?),
        };

        let note = match f.get("note") {
            None => None,
            Some(v) => {
                let n = non_empty_str(Some(v))?;
                reject_secret_str(&n)?;
                Some(n)
            }
        };

        windows.push(WindowSpec {
            id,
            title,
            group,
            kind,
            kind_from,
            period_seconds,
            used: f.get("used").map(parse_value_source).transpose()?,
            limit: f.get("limit").map(parse_value_source).transpose()?,
            remaining: f.get("remaining").map(parse_value_source).transpose()?,
            percent_used: f.get("percentUsed").map(parse_value_source).transpose()?,
            percent_remaining: f
                .get("percentRemaining")
                .map(parse_value_source)
                .transpose()?,
            fraction_used: f.get("fractionUsed").map(parse_value_source).transpose()?,
            fraction_remaining: f
                .get("fractionRemaining")
                .map(parse_value_source)
                .transpose()?,
            resets_at,
            note,
        });
    }
    Ok(windows)
}

fn parse_facts(val: Option<&Value>) -> Result<Vec<FactSpec>, ProviderError> {
    let arr = val.and_then(Value::as_array).ok_or_else(invalid_def)?;
    let mut facts = Vec::with_capacity(arr.len());
    for item in arr {
        let f = check_object(
            Some(item),
            &["label", "value", "style"],
            &["currency", "minus"],
        )?;
        let label = non_empty_str(f.get("label"))?;
        reject_secret_str(&label)?;
        let style = non_empty_str(f.get("style"))?;
        if !matches!(
            style.as_str(),
            "text" | "capitalized" | "number" | "compact" | "currency" | "percent" | "yesNo"
        ) {
            return Err(invalid_def());
        }
        let value = parse_value_source(f.get("value").ok_or_else(invalid_def)?)?;
        let currency = f.get("currency").map(parse_value_source).transpose()?;
        let minus = f.get("minus").map(parse_value_source).transpose()?;
        facts.push(FactSpec {
            label,
            value,
            style,
            currency,
            minus,
        });
    }
    Ok(facts)
}

fn parse_plan(val: &Value) -> Result<PlanSpec, ProviderError> {
    let f = check_object(Some(val), &["path"], &["from", "style"])?;
    let style = match f.get("style") {
        None => "text".to_string(),
        Some(v) => non_empty_str(Some(v))?,
    };
    if style != "text" && style != "capitalized" {
        return Err(invalid_def());
    }
    let from = match f.get("from") {
        None => None,
        Some(v) => Some(non_empty_str(Some(v))?),
    };
    Ok(PlanSpec {
        from,
        path: parse_source_path(f.get("path"))?,
        style,
    })
}

fn parse_value_source(val: &Value) -> Result<ValueSource, ProviderError> {
    if let Some(obj) = val.as_object() {
        if obj.contains_key("literal") {
            let f = check_object(Some(val), &["literal"], &[])?;
            let lit = f.get("literal").cloned().unwrap_or(Value::Null);
            reject_secret_value(&lit)?;
            return Ok(ValueSource {
                origin: ValueOrigin::Literal(lit),
            });
        }
        let f = check_object(
            Some(val),
            &["path"],
            &["from", "scale", "negate", "aggregate"],
        )?;
        let path = parse_source_path(f.get("path"))?;
        let from = match f.get("from") {
            None => None,
            Some(v) => Some(non_empty_str(Some(v))?),
        };
        let scale = match f.get("scale") {
            None => None,
            Some(v) => Some(
                v.as_f64()
                    .filter(|n| n.is_finite())
                    .ok_or_else(invalid_def)?,
            ),
        };
        let negate = match f.get("negate") {
            None => false,
            Some(v) => v.as_bool().ok_or_else(invalid_def)?,
        };
        let aggregate = match f.get("aggregate") {
            None => None,
            Some(v) => {
                let s = non_empty_str(Some(v))?;
                if s == "sum" {
                    Some(AggregateKind::Sum)
                } else {
                    return Err(invalid_def());
                }
            }
        };
        return Ok(ValueSource {
            origin: ValueOrigin::Path {
                from,
                path,
                scale,
                negate,
                aggregate,
            },
        });
    }
    match val {
        Value::String(_) | Value::Number(_) | Value::Bool(_) | Value::Null => {
            reject_secret_value(val)?;
            Ok(ValueSource {
                origin: ValueOrigin::Literal(val.clone()),
            })
        }
        _ => Err(invalid_def()),
    }
}

fn parse_reset_source(val: &Value) -> Result<ResetSource, ProviderError> {
    let obj = val.as_object().ok_or_else(invalid_def)?;
    if obj.contains_key("rule") {
        let f = check_object(Some(val), &["rule"], &[])?;
        let rule = match non_empty_str(f.get("rule"))?.as_str() {
            "nextMidnightUTC" => ResetRule::NextMidnightUtc,
            "startOfNextMonthUTC" => ResetRule::StartOfNextMonthUtc,
            _ => return Err(invalid_def()),
        };
        return Ok(ResetSource::Rule(rule));
    }
    let f = check_object(Some(val), &["path", "format"], &["from"])?;
    let format = match non_empty_str(f.get("format"))?.as_str() {
        "rfc3339" => ResetFormat::Rfc3339,
        "epochSeconds" => ResetFormat::EpochSeconds,
        "epochMilliseconds" => ResetFormat::EpochMilliseconds,
        _ => return Err(invalid_def()),
    };
    let from = match f.get("from") {
        None => None,
        Some(v) => Some(non_empty_str(Some(v))?),
    };
    Ok(ResetSource::Path {
        from,
        path: parse_source_path(f.get("path"))?,
        format,
    })
}

fn parse_source_path(val: Option<&Value>) -> Result<String, ProviderError> {
    let path = non_empty_str(val)?;
    reject_secret_str(&path)?;
    if !source_path_regex().is_match(&path) {
        return Err(invalid_def());
    }
    Ok(path)
}

fn is_valid_window_kind(k: &str) -> bool {
    matches!(k, "fiveHour" | "daily" | "weekly" | "monthly" | "custom")
}

fn id_regex() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    R.get_or_init(|| Regex::new(r"^[a-z0-9]+(?:-[a-z0-9]+)*$").expect("id regex"))
}

fn env_name_regex() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    R.get_or_init(|| Regex::new(r"^[A-Z][A-Z0-9_]*$").expect("env regex"))
}

fn setting_key_regex() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    R.get_or_init(|| Regex::new(r"^[A-Za-z][A-Za-z0-9]*$").expect("setting key regex"))
}

fn tint_regex() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    R.get_or_init(|| Regex::new(r"^#[0-9A-Fa-f]{6}$").expect("tint regex"))
}

fn source_path_regex() -> &'static Regex {
    static R: OnceLock<Regex> = OnceLock::new();
    R.get_or_init(|| {
        Regex::new(
            r"^[A-Za-z_][A-Za-z0-9_-]*(\[(\d+|\*|[A-Za-z_][A-Za-z0-9_-]*=(\{\{setting:[A-Za-z][A-Za-z0-9]*\}\}|[^\]\.]+))\])?(\.[A-Za-z_][A-Za-z0-9_-]*(\[(\d+|\*|[A-Za-z_][A-Za-z0-9_-]*=(\{\{setting:[A-Za-z][A-Za-z0-9]*\}\}|[^\]\.]+))\])?)*$",
        )
        .expect("source path regex")
    })
}

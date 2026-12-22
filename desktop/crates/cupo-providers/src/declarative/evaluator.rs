//! Pure Schema-1 declarative provider evaluator matching `DeclarativeEvaluator*.swift` 1:1.

use std::collections::{BTreeMap, BTreeSet};

use chrono::{DateTime, Datelike, Duration, TimeZone, Utc};
use serde_json::Value;
use url::Url;

use cupo_core::models::{
    add_utc_months, datetime_from_unix_f64, days_in_month, ProviderError, QuotaWindow, UsageFact,
    WindowKind,
};

use crate::declarative::format::{
    capitalize_first, compact, render_capitalized, render_compact, render_currency, render_number,
    render_percent, render_text, render_yes_no, FactValue,
};
use crate::declarative::schema::{
    AggregateKind, DeclarativeDefinition, FactSpec, PlanSpec, ResetFormat, ResetRule, ResetSource,
    ValueOrigin, ValueSource, WindowSpec,
};
use crate::env::{is_loopback_host, HttpClient, HttpRequest, HttpResponse, SecretString};
use crate::money::json_f64;

#[derive(Debug, Clone, PartialEq)]
pub struct DeclarativeResult {
    pub plan_name: Option<String>,
    pub windows: Vec<QuotaWindow>,
    pub facts: Vec<UsageFact>,
}

pub struct DeclarativeEvaluator;

impl DeclarativeEvaluator {
    pub async fn read(
        definition: &DeclarativeDefinition,
        secret: &SecretString,
        settings: &BTreeMap<String, String>,
        http: &dyn HttpClient,
        now: DateTime<Utc>,
    ) -> Result<DeclarativeResult, ProviderError> {
        if secret.is_empty() {
            return Err(ProviderError::NeedsAuthentication(
                "Check the API key.".to_string(),
            ));
        }

        let mut responses: BTreeMap<String, Value> = BTreeMap::new();
        let mut captures: BTreeMap<String, Value> = BTreeMap::new();

        for req in &definition.requests {
            let url = resolve_url(
                &req.url_template,
                secret.expose(),
                settings,
                &captures,
                definition.self_hosted,
                now,
            )?;

            let mut headers = BTreeMap::new();
            for (name, val_template) in &req.headers {
                headers.insert(
                    name.clone(),
                    resolve_template(
                        val_template,
                        secret.expose(),
                        settings,
                        &captures,
                        now,
                        false,
                    ),
                );
            }

            let body = if let Some(template_body) = &req.body {
                let resolved =
                    resolve_json(template_body, secret.expose(), settings, &captures, now);
                let sorted = sort_json(resolved);
                Some(serde_json::to_vec(&sorted).map_err(|_| {
                    ProviderError::InvalidResponse(
                        "Could not encode declarative request body.".to_string(),
                    )
                })?)
            } else {
                None
            };

            let http_request = HttpRequest {
                method: req.method.clone(),
                url,
                headers,
                body,
            };

            let response = http.send(http_request).await.map_err(|err| match err {
                ProviderError::Network(_) => err,
                _ => ProviderError::Network("Could not reach the provider right now.".to_string()),
            })?;

            map_status(&response, &req.ok_statuses, now)?;

            let payload: Value = serde_json::from_slice(&response.body).map_err(|_| {
                ProviderError::InvalidResponse(
                    "The provider sent a response Cupo could not read.".to_string(),
                )
            })?;

            for cap in &req.captures {
                let Some(val) =
                    value_at_path(&cap.path, &payload, settings).filter(|v| !v.is_null())
                else {
                    return Err(ProviderError::InvalidResponse(
                        "The provider sent a response Cupo could not read.".to_string(),
                    ));
                };
                captures.insert(cap.name.clone(), val);
            }
            responses.insert(req.id.clone(), payload);
        }

        let default_req_id = definition.requests.first().map(|r| r.id.as_str());
        let plan_name = resolve_plan(
            definition.plan.as_ref(),
            &responses,
            settings,
            default_req_id,
        );
        let windows: Vec<QuotaWindow> = definition
            .windows
            .iter()
            .filter_map(|w| resolve_window(w, &responses, settings, now, default_req_id))
            .collect();
        let facts: Vec<UsageFact> = definition
            .facts
            .iter()
            .filter_map(|f| resolve_fact(f, &responses, settings, default_req_id))
            .collect();

        if plan_name.is_none() && windows.is_empty() && facts.is_empty() {
            return Err(ProviderError::InvalidResponse(
                "The provider sent a response Cupo could not read.".to_string(),
            ));
        }

        Ok(DeclarativeResult {
            plan_name,
            windows,
            facts,
        })
    }
}

fn map_status(
    response: &HttpResponse,
    ok_statuses: &BTreeSet<u16>,
    now: DateTime<Utc>,
) -> Result<(), ProviderError> {
    if ok_statuses.contains(&response.status) {
        return Ok(());
    }
    match response.status {
        401 | 403 => Err(ProviderError::NeedsAuthentication(
            "Check the API key.".to_string(),
        )),
        429 => Err(ProviderError::RateLimited {
            retry_after: response.retry_after(now),
        }),
        300..=399 => Err(ProviderError::InvalidResponse(
            "The provider sent a redirect that Cupo does not follow.".to_string(),
        )),
        500..=599 => Err(ProviderError::Network(
            "Could not reach the provider right now.".to_string(),
        )),
        _ => Err(ProviderError::Unavailable(
            "The provider has no usage available for this account.".to_string(),
        )),
    }
}

fn invalid_syntax() -> ProviderError {
    ProviderError::InvalidResponse(
        "The declarative provider definition is invalid or uses unsupported syntax.".to_string(),
    )
}

fn resolve_url(
    template: &str,
    secret: &str,
    settings: &BTreeMap<String, String>,
    captures: &BTreeMap<String, Value>,
    self_hosted: bool,
    now: DateTime<Utc>,
) -> Result<String, ProviderError> {
    let resolved = if self_hosted {
        resolve_self_hosted_url(template, secret, settings, captures, now)?
    } else {
        resolve_template(template, secret, settings, captures, now, true)
    };

    let parsed = Url::parse(&resolved).map_err(|_| invalid_syntax())?;
    let host = parsed
        .host_str()
        .filter(|h| !h.is_empty())
        .ok_or_else(invalid_syntax)?;

    if self_hosted {
        match parsed.scheme() {
            "https" => {}
            "http" if is_loopback_host(host) => {}
            _ => return Err(invalid_syntax()),
        }
    } else {
        if parsed.scheme() != "https" {
            return Err(invalid_syntax());
        }
        let expected_host = template_literal_host(template).ok_or_else(invalid_syntax)?;
        if !host.eq_ignore_ascii_case(&expected_host) {
            return Err(invalid_syntax());
        }
    }

    Ok(resolved)
}

fn resolve_self_hosted_url(
    template: &str,
    secret: &str,
    settings: &BTreeMap<String, String>,
    captures: &BTreeMap<String, Value>,
    now: DateTime<Utc>,
) -> Result<String, ProviderError> {
    const PREFIX: &str = "{{setting:baseURL}}";
    let Some(remainder) = template.strip_prefix(PREFIX) else {
        return Err(invalid_syntax());
    };
    let raw_base = settings.get("baseURL").map(|s| s.trim()).unwrap_or("");
    if raw_base.is_empty() {
        return Err(invalid_syntax());
    }
    let parsed = Url::parse(raw_base).map_err(|_| invalid_syntax())?;
    let host = parsed
        .host_str()
        .filter(|h| !h.is_empty())
        .ok_or_else(invalid_syntax)?;
    let scheme_ok =
        parsed.scheme() == "https" || (parsed.scheme() == "http" && is_loopback_host(host));
    if !scheme_ok
        || !parsed.username().is_empty()
        || parsed.password().is_some()
        || parsed.query().is_some()
        || parsed.fragment().is_some()
    {
        return Err(invalid_syntax());
    }
    let normalized_base = raw_base.trim_end_matches('/');
    let resolved_remainder = resolve_template(remainder, secret, settings, captures, now, true);
    Ok(format!("{normalized_base}{resolved_remainder}"))
}

fn template_literal_host(template: &str) -> Option<String> {
    let (_, after_scheme) = template.split_once("://")?;
    let authority = after_scheme.split(['/', '?', '#']).next()?;
    let authority = authority
        .rsplit_once('@')
        .map(|(_, r)| r)
        .unwrap_or(authority);
    if authority.starts_with('[') {
        let end = authority.find(']')?;
        return Some(authority[1..end].to_string());
    }
    let host = authority
        .rsplit_once(':')
        .map(|(h, _)| h)
        .unwrap_or(authority);
    if host.is_empty() {
        None
    } else {
        Some(host.to_string())
    }
}

fn resolve_template(
    template: &str,
    secret: &str,
    settings: &BTreeMap<String, String>,
    captures: &BTreeMap<String, Value>,
    now: DateTime<Utc>,
    percent_encode: bool,
) -> String {
    let mut result = String::with_capacity(template.len());
    let mut rest = template;
    while let Some(open) = rest.find("{{") {
        result.push_str(&rest[..open]);
        let after_open = &rest[open + 2..];
        let Some(close) = after_open.find("}}") else {
            result.push_str(&rest[open..]);
            return result;
        };
        let token = &after_open[..close];
        let replacement = resolve_token(token, secret, settings, captures, now);
        // Settings and captures are percent-encoded in URLs; time tokens stay literal.
        let encode =
            percent_encode && (token.starts_with("setting:") || token.starts_with("capture:"));
        if encode {
            result.push_str(&percent_encode_value(&replacement));
        } else {
            result.push_str(&replacement);
        }
        rest = &after_open[close + 2..];
    }
    result.push_str(rest);
    result
}

fn resolve_token(
    token: &str,
    secret: &str,
    settings: &BTreeMap<String, String>,
    captures: &BTreeMap<String, Value>,
    now: DateTime<Utc>,
) -> String {
    if token == "secret" {
        return secret.to_string();
    }
    if let Some(key) = token.strip_prefix("setting:") {
        return settings.get(key).cloned().unwrap_or_default();
    }
    if let Some(name) = token.strip_prefix("capture:") {
        return captures
            .get(name)
            .and_then(text_for_value)
            .unwrap_or_default();
    }
    if let Some(spec) = token.strip_prefix("time:") {
        return resolve_time_token(spec, now).unwrap_or_default();
    }
    String::new()
}

fn resolve_time_token(spec: &str, now: DateTime<Utc>) -> Option<String> {
    let (anchor, format) = spec.rsplit_once(':')?;
    let date = match anchor {
        "now" => now,
        "startOfDayUTC" => Utc
            .with_ymd_and_hms(now.year(), now.month(), now.day(), 0, 0, 0)
            .single()?,
        "startOfMonthUTC" => Utc
            .with_ymd_and_hms(now.year(), now.month(), 1, 0, 0, 0)
            .single()?,
        other => {
            let inner = other.strip_prefix("daysAgo(")?.strip_suffix(')')?;
            let days: i64 = inner.parse().ok()?;
            if !(1..=366).contains(&days) {
                return None;
            }
            now - Duration::days(days)
        }
    };

    match format {
        "epochSeconds" => Some(date.timestamp().to_string()),
        "epochMilliseconds" => Some(date.timestamp_millis().to_string()),
        "rfc3339" => Some(date.to_rfc3339_opts(chrono::SecondsFormat::Secs, true)),
        "date" => Some(format!(
            "{:04}-{:02}-{:02}",
            date.year(),
            date.month(),
            date.day()
        )),
        _ => None,
    }
}

fn resolve_json(
    value: &Value,
    secret: &str,
    settings: &BTreeMap<String, String>,
    captures: &BTreeMap<String, Value>,
    now: DateTime<Utc>,
) -> Value {
    match value {
        Value::String(s) => {
            Value::String(resolve_template(s, secret, settings, captures, now, false))
        }
        Value::Array(arr) => Value::Array(
            arr.iter()
                .map(|v| resolve_json(v, secret, settings, captures, now))
                .collect(),
        ),
        Value::Object(map) => {
            let mut out = serde_json::Map::new();
            for (k, v) in map {
                out.insert(k.clone(), resolve_json(v, secret, settings, captures, now));
            }
            Value::Object(out)
        }
        other => other.clone(),
    }
}

fn sort_json(value: Value) -> Value {
    match value {
        Value::Object(map) => {
            let mut pairs: Vec<(String, Value)> =
                map.into_iter().map(|(k, v)| (k, sort_json(v))).collect();
            pairs.sort_by(|a, b| a.0.cmp(&b.0));
            let mut out = serde_json::Map::new();
            for (k, v) in pairs {
                out.insert(k, v);
            }
            Value::Object(out)
        }
        Value::Array(arr) => Value::Array(arr.into_iter().map(sort_json).collect()),
        other => other,
    }
}

/// Allows ONLY ASCII alphanumerics + `-`, `_`, `~` (matches `DeclarativeEvaluator+Support.swift` so `.` is encoded!).
fn percent_encode_value(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    for byte in value.bytes() {
        if byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_' | b'~') {
            out.push(byte as char);
        } else {
            out.push_str(&format!("%{byte:02X}"));
        }
    }
    out
}

fn text_for_value(value: &Value) -> Option<String> {
    match value {
        Value::String(s) => Some(s.clone()),
        Value::Number(n) => {
            if let Some(i) = n.as_i64() {
                return Some(i.to_string());
            }
            if let Some(u) = n.as_u64() {
                return Some(u.to_string());
            }
            let f = n.as_f64().filter(|x| x.is_finite())?;
            if f.fract() == 0.0 && f.abs() < 1e15 {
                Some((f as i64).to_string())
            } else {
                Some(f.to_string())
            }
        }
        Value::Bool(b) => Some(if *b { "true" } else { "false" }.to_string()),
        _ => None,
    }
}

// MARK: - Path traversal & aggregates

#[derive(Debug, Clone)]
struct PathSegment {
    key: String,
    selector: Option<Selector>,
}

#[derive(Debug, Clone)]
enum Selector {
    Index(usize),
    KeyValue { key: String, value: String },
    Wildcard,
}

fn split_path(path: &str) -> Vec<PathSegment> {
    let mut segments = Vec::new();
    let mut current = String::new();
    let mut bracket_depth = 0usize;
    for ch in path.chars() {
        if ch == '[' && bracket_depth == 0 {
            bracket_depth += 1;
            current.push(ch);
        } else if ch == ']' && bracket_depth > 0 {
            bracket_depth -= 1;
            current.push(ch);
        } else if ch == '.' && bracket_depth == 0 {
            if let Some(seg) = parse_segment(&current) {
                segments.push(seg);
            }
            current.clear();
        } else {
            current.push(ch);
        }
    }
    if let Some(seg) = parse_segment(&current) {
        segments.push(seg);
    }
    segments
}

fn parse_segment(raw: &str) -> Option<PathSegment> {
    if raw.is_empty() {
        return None;
    }
    let Some(open) = raw.find('[') else {
        return Some(PathSegment {
            key: raw.to_string(),
            selector: None,
        });
    };
    if !raw.ends_with(']') {
        return Some(PathSegment {
            key: raw.to_string(),
            selector: None,
        });
    }
    let key = raw[..open].to_string();
    let inside = &raw[open + 1..raw.len() - 1];
    if inside == "*" {
        return Some(PathSegment {
            key,
            selector: Some(Selector::Wildcard),
        });
    }
    if let Ok(index) = inside.parse::<usize>() {
        return Some(PathSegment {
            key,
            selector: Some(Selector::Index(index)),
        });
    }
    if let Some((k, v)) = inside.split_once('=') {
        return Some(PathSegment {
            key,
            selector: Some(Selector::KeyValue {
                key: k.to_string(),
                value: v.to_string(),
            }),
        });
    }
    Some(PathSegment {
        key: raw.to_string(),
        selector: None,
    })
}

fn resolve_segment<'a>(
    segment: &PathSegment,
    current: &'a Value,
    settings: &BTreeMap<String, String>,
) -> Option<&'a Value> {
    let val = current.as_object()?.get(&segment.key)?;
    let Some(sel) = &segment.selector else {
        return Some(val);
    };
    match sel {
        Selector::Index(idx) => val.as_array()?.get(*idx),
        Selector::Wildcard => Some(val),
        Selector::KeyValue { key, value } => {
            let arr = val.as_array()?;
            let expected =
                resolve_template(value, "", settings, &BTreeMap::new(), Utc::now(), false);
            arr.iter().find(|elem| {
                elem.as_object()
                    .and_then(|m| m.get(key))
                    .and_then(text_for_value)
                    .as_deref()
                    == Some(expected.as_str())
            })
        }
    }
}

fn value_at_path(path: &str, root: &Value, settings: &BTreeMap<String, String>) -> Option<Value> {
    let segments = split_path(path);
    let mut current = root;
    for seg in &segments {
        current = resolve_segment(seg, current, settings)?;
    }
    if current.is_null() {
        None
    } else {
        Some(current.clone())
    }
}

fn collect_values<'a>(
    segments: &[PathSegment],
    current: &'a Value,
    settings: &BTreeMap<String, String>,
    out: &mut Vec<&'a Value>,
) {
    let Some((first, rest)) = segments.split_first() else {
        if !current.is_null() {
            out.push(current);
        }
        return;
    };
    match first.selector {
        Some(Selector::Wildcard) => {
            if let Some(arr) = current
                .as_object()
                .and_then(|m| m.get(&first.key))
                .and_then(Value::as_array)
            {
                for elem in arr {
                    collect_values(rest, elem, settings, out);
                }
            }
        }
        _ => {
            if let Some(next) = resolve_segment(first, current, settings) {
                collect_values(rest, next, settings, out);
            }
        }
    }
}

fn aggregate_sum(path: &str, root: &Value, settings: &BTreeMap<String, String>) -> Option<Value> {
    let segments = split_path(path);
    let mut vals = Vec::new();
    collect_values(&segments, root, settings, &mut vals);
    let mut sum = 0.0;
    let mut found = false;
    for v in vals {
        if let Some(n) = json_f64(v) {
            sum += n;
            found = true;
        }
    }
    if found && sum.is_finite() {
        serde_json::Number::from_f64(sum).map(Value::Number)
    } else {
        None
    }
}

fn response_value(
    source: &ValueSource,
    responses: &BTreeMap<String, Value>,
    settings: &BTreeMap<String, String>,
    default_req_id: Option<&str>,
) -> Option<Value> {
    match &source.origin {
        ValueOrigin::Literal(v) => Some(v.clone()),
        ValueOrigin::Path {
            from,
            path,
            aggregate,
            ..
        } => {
            let req_id = from.as_deref().or(default_req_id)?;
            let root = responses.get(req_id)?;
            if *aggregate == Some(AggregateKind::Sum) {
                aggregate_sum(path, root, settings)
            } else {
                value_at_path(path, root, settings)
            }
        }
    }
}

fn extract_number(raw: &Value, source: &ValueSource) -> Option<f64> {
    let mut result = json_f64(raw)?;
    if let ValueOrigin::Path { scale, negate, .. } = &source.origin {
        if let Some(s) = scale {
            result *= s;
        }
        if *negate {
            result = -result;
        }
    }
    if result.is_finite() {
        Some(result)
    } else {
        None
    }
}

fn numeric_value(
    source: &ValueSource,
    responses: &BTreeMap<String, Value>,
    settings: &BTreeMap<String, String>,
    default_req_id: Option<&str>,
) -> Option<f64> {
    let raw = response_value(source, responses, settings, default_req_id)?;
    extract_number(&raw, source)
}

// MARK: - Plan, Fact, Window Resolution

fn resolve_plan(
    plan: Option<&PlanSpec>,
    responses: &BTreeMap<String, Value>,
    settings: &BTreeMap<String, String>,
    default_req_id: Option<&str>,
) -> Option<String> {
    let plan = plan?;
    let req_id = plan.from.as_deref().or(default_req_id)?;
    let root = responses.get(req_id)?;
    let val = value_at_path(&plan.path, root, settings)?;
    let text = text_for_value(&val)?;
    if text.is_empty() {
        return None;
    }
    if plan.style == "capitalized" {
        Some(capitalize_first(&text))
    } else {
        Some(text)
    }
}

fn resolve_fact(
    fact: &FactSpec,
    responses: &BTreeMap<String, Value>,
    settings: &BTreeMap<String, String>,
    default_req_id: Option<&str>,
) -> Option<UsageFact> {
    let raw = response_value(&fact.value, responses, settings, default_req_id)?;
    let mut val = if let Some(b) = raw.as_bool() {
        FactValue::Bool(b)
    } else if let Some(n) = extract_number(&raw, &fact.value) {
        FactValue::Number(n)
    } else {
        let s = raw.as_str()?;
        FactValue::Text(s.to_string())
    };

    if let Some(minus_src) = &fact.minus {
        if let (Some(minus_val), FactValue::Number(num)) = (
            numeric_value(minus_src, responses, settings, default_req_id),
            &val,
        ) {
            val = FactValue::Number(num - minus_val);
        }
    }

    let rendered = match fact.style.as_str() {
        "text" => render_text(&val),
        "capitalized" => render_capitalized(&val),
        "number" => render_number(&val),
        "compact" => render_compact(&val),
        "currency" => {
            let cur = fact.currency.as_ref().and_then(|c| {
                response_value(c, responses, settings, default_req_id)
                    .and_then(|v| v.as_str().map(str::to_string))
            });
            render_currency(&val, cur.as_deref())
        }
        "percent" => render_percent(&val),
        "yesNo" => render_yes_no(&val),
        _ => None,
    }?;
    Some(UsageFact::new(fact.label.clone(), rendered))
}

struct UsageValues {
    used: Option<f64>,
    limit: Option<f64>,
    remaining: Option<f64>,
    fraction: f64,
}

fn resolve_window(
    window: &WindowSpec,
    responses: &BTreeMap<String, Value>,
    settings: &BTreeMap<String, String>,
    now: DateTime<Utc>,
    default_req_id: Option<&str>,
) -> Option<QuotaWindow> {
    let usage = resolve_used_fraction(window, responses, settings, default_req_id)?;
    let kind_str = resolve_window_kind(window, responses, settings, default_req_id);
    let resets_at = resolve_reset(
        window.resets_at.as_ref(),
        responses,
        settings,
        now,
        default_req_id,
    );
    let duration = resolve_duration(window, kind_str.as_deref(), resets_at);
    let note = resolve_note(
        window.note.as_deref(),
        usage.used,
        usage.limit,
        usage.remaining,
    );

    let kind = match kind_str.as_deref() {
        Some("fiveHour") => WindowKind::FiveHour,
        Some("daily") => WindowKind::Daily,
        Some("weekly") => WindowKind::Weekly,
        Some("monthly") => WindowKind::Monthly,
        _ => WindowKind::Custom,
    };

    let mut qw = QuotaWindow::new(&window.id, kind, &window.title, usage.fraction);
    qw.group = window.group.clone();
    qw.resets_at = resets_at;
    qw.duration = duration;
    qw.note = note;
    Some(qw)
}

fn resolve_used_fraction(
    window: &WindowSpec,
    responses: &BTreeMap<String, Value>,
    settings: &BTreeMap<String, String>,
    default_req_id: Option<&str>,
) -> Option<UsageValues> {
    let used = window
        .used
        .as_ref()
        .and_then(|s| numeric_value(s, responses, settings, default_req_id));
    let limit = window
        .limit
        .as_ref()
        .and_then(|s| numeric_value(s, responses, settings, default_req_id));
    let remaining = window
        .remaining
        .as_ref()
        .and_then(|s| numeric_value(s, responses, settings, default_req_id));

    if let Some(pct_used) = window
        .percent_used
        .as_ref()
        .and_then(|s| numeric_value(s, responses, settings, default_req_id))
    {
        return Some(UsageValues {
            used,
            limit,
            remaining,
            fraction: QuotaWindow::clamp(pct_used / 100.0),
        });
    }
    if let Some(pct_rem) = window
        .percent_remaining
        .as_ref()
        .and_then(|s| numeric_value(s, responses, settings, default_req_id))
    {
        return Some(UsageValues {
            used,
            limit,
            remaining,
            fraction: QuotaWindow::clamp(1.0 - pct_rem / 100.0),
        });
    }
    if let Some(frac_used) = window
        .fraction_used
        .as_ref()
        .and_then(|s| numeric_value(s, responses, settings, default_req_id))
    {
        return Some(UsageValues {
            used,
            limit,
            remaining,
            fraction: QuotaWindow::clamp(frac_used),
        });
    }
    if let Some(frac_rem) = window
        .fraction_remaining
        .as_ref()
        .and_then(|s| numeric_value(s, responses, settings, default_req_id))
    {
        return Some(UsageValues {
            used,
            limit,
            remaining,
            fraction: QuotaWindow::clamp(1.0 - frac_rem),
        });
    }
    if let (Some(u), Some(l)) = (used, limit) {
        if l > 0.0 {
            let raw = u / l;
            let fraction = if raw.is_finite() {
                QuotaWindow::clamp(raw)
            } else if u > 0.0 {
                1.0
            } else {
                0.0
            };
            let rem = if (l - u).is_finite() {
                Some((l - u).max(0.0))
            } else {
                None
            };
            return Some(UsageValues {
                used: Some(u),
                limit: Some(l),
                remaining: rem,
                fraction,
            });
        }
    }
    if let (Some(r), Some(l)) = (remaining, limit) {
        if l > 0.0 {
            let raw_rem = r / l;
            let fraction = if raw_rem.is_finite() {
                QuotaWindow::clamp(1.0 - raw_rem)
            } else {
                0.0
            };
            let used_val = if (l - r).is_finite() {
                Some(l - r)
            } else {
                None
            };
            return Some(UsageValues {
                used: used_val,
                limit: Some(l),
                remaining: Some(r.max(0.0)),
                fraction,
            });
        }
    }
    None
}

fn resolve_window_kind(
    window: &WindowSpec,
    responses: &BTreeMap<String, Value>,
    settings: &BTreeMap<String, String>,
    default_req_id: Option<&str>,
) -> Option<String> {
    if let Some(kf) = &window.kind_from {
        let req_id = kf.from.as_deref().or(default_req_id)?;
        let root = responses.get(req_id)?;
        let raw = value_at_path(&kf.path, root, settings)?;
        let key = text_for_value(&raw)?;
        return kf.map.get(&key).cloned();
    }
    window.kind.clone()
}

fn resolve_reset(
    reset: Option<&ResetSource>,
    responses: &BTreeMap<String, Value>,
    settings: &BTreeMap<String, String>,
    now: DateTime<Utc>,
    default_req_id: Option<&str>,
) -> Option<DateTime<Utc>> {
    let dt = match reset? {
        ResetSource::Rule(ResetRule::NextMidnightUtc) => {
            let start = Utc
                .with_ymd_and_hms(now.year(), now.month(), now.day(), 0, 0, 0)
                .single()?;
            start + Duration::days(1)
        }
        ResetSource::Rule(ResetRule::StartOfNextMonthUtc) => {
            let start = Utc
                .with_ymd_and_hms(now.year(), now.month(), 1, 0, 0, 0)
                .single()?;
            add_utc_months(start, 1)?
        }
        ResetSource::Path { from, path, format } => {
            let req_id = from.as_deref().or(default_req_id)?;
            let root = responses.get(req_id)?;
            let raw = value_at_path(path, root, settings)?;
            match format {
                ResetFormat::Rfc3339 => {
                    let s = raw.as_str()?;
                    DateTime::parse_from_rfc3339(s)
                        .ok()
                        .map(|d| d.with_timezone(&Utc))?
                }
                ResetFormat::EpochSeconds => {
                    let num = json_f64(&raw)?;
                    datetime_from_unix_f64(num)?
                }
                ResetFormat::EpochMilliseconds => {
                    let num = json_f64(&raw)?;
                    datetime_from_unix_f64(num / 1000.0)?
                }
            }
        }
    };
    if dt > now {
        Some(dt)
    } else {
        None
    }
}

fn resolve_duration(
    window: &WindowSpec,
    kind: Option<&str>,
    resets_at: Option<DateTime<Utc>>,
) -> Option<f64> {
    if let Some(secs) = window.period_seconds {
        return Some(secs as f64);
    }
    match kind {
        Some("fiveHour") => Some(18_000.0),
        Some("daily") => Some(86_400.0),
        Some("weekly") => Some(604_800.0),
        Some("monthly") => {
            if let Some(r) = resets_at {
                let prev = r - Duration::seconds(1);
                if let Some(days) = days_in_month(prev.year(), prev.month()) {
                    return Some(f64::from(days) * 86_400.0);
                }
            }
            Some(2_592_000.0)
        }
        _ => None,
    }
}

fn resolve_note(
    template: Option<&str>,
    used: Option<f64>,
    limit: Option<f64>,
    remaining: Option<f64>,
) -> Option<String> {
    let mut out = template?.to_string();
    for (token, val) in [
        ("{{used}}", used),
        ("{{limit}}", limit),
        ("{{remaining}}", remaining),
    ] {
        if out.contains(token) {
            let num = val?;
            out = out.replace(token, &compact(num));
        }
    }
    Some(out)
}

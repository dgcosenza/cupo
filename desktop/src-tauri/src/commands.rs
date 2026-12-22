//! All 26 Tauri v2 IPC commands matching `desktop/ui/src/ipc.ts` 100% verbatim.

use chrono::Utc;
use tauri::{AppHandle, Emitter, State};
use tauri_plugin_notification::NotificationExt;
use tauri_plugin_opener::OpenerExt;
use url::Url;

use cupo_core::models::{AgentAccount, HistoryPoint};
use cupo_core::notifications::UsageNotificationEvent;
use cupo_core::settings::AppSettings;

use crate::popover;
use crate::state::{
    format_notification_text, AiRewireActionRequest, AiRewireStatusDto, AppEngine, AppStatePayload,
    DetectionEntry, DuplicateAccountResponse, ManualWindowUpdate, TestConnectionResult,
};
use crate::tray;

/// Broadcasts `cupo://state-updated` to all windows, refreshes tray icon/tooltip,
/// and dispatches any planned OS notifications.
pub fn broadcast_state_and_notify(
    app: &AppHandle,
    engine: &AppEngine,
    payload: &AppStatePayload,
    events: &[UsageNotificationEvent],
) {
    let _ = app.emit("cupo://state-updated", payload);

    let accounts = payload.accounts.clone();
    let settings = payload.settings.clone();
    let snapshots = payload
        .snapshots
        .iter()
        .filter_map(|(k, v)| uuid::Uuid::parse_str(k).ok().map(|id| (id, v.clone())))
        .collect();
    let summary = crate::state::compute_tray_summary(&accounts, &snapshots, &settings, Utc::now());
    tray::update_tray(app, &summary);

    if !engine.is_demo() && !events.is_empty() {
        let now = Utc::now();
        for ev in events {
            let (title, body) = format_notification_text(ev, settings.display_mode, now);
            let _ = app.notification().builder().title(title).body(body).show();
        }
    }
}

#[tauri::command]
pub async fn get_state(engine: State<'_, AppEngine>) -> Result<AppStatePayload, String> {
    Ok(engine.get_state().await)
}

#[tauri::command]
pub async fn refresh_all(
    app: AppHandle,
    engine: State<'_, AppEngine>,
) -> Result<AppStatePayload, String> {
    let (payload, events) = engine.refresh_all().await;
    broadcast_state_and_notify(&app, &engine, &payload, &events);
    Ok(payload)
}

#[tauri::command]
pub async fn refresh_account(
    app: AppHandle,
    engine: State<'_, AppEngine>,
    account_id: String,
) -> Result<AppStatePayload, String> {
    let (payload, events) = engine.refresh_account(&account_id).await?;
    broadcast_state_and_notify(&app, &engine, &payload, &events);
    Ok(payload)
}

#[tauri::command]
pub async fn save_account(
    app: AppHandle,
    engine: State<'_, AppEngine>,
    account: AgentAccount,
) -> Result<AppStatePayload, String> {
    let payload = engine.save_account(account).await?;
    broadcast_state_and_notify(&app, &engine, &payload, &[]);
    Ok(payload)
}

#[tauri::command]
pub async fn delete_account(
    app: AppHandle,
    engine: State<'_, AppEngine>,
    account_id: String,
) -> Result<AppStatePayload, String> {
    let payload = engine.delete_account(&account_id).await?;
    broadcast_state_and_notify(&app, &engine, &payload, &[]);
    Ok(payload)
}

#[tauri::command]
pub async fn duplicate_account(
    app: AppHandle,
    engine: State<'_, AppEngine>,
    account_id: String,
) -> Result<DuplicateAccountResponse, String> {
    let resp = engine.duplicate_account(&account_id).await?;
    broadcast_state_and_notify(&app, &engine, &resp.state, &[]);
    Ok(resp)
}

#[tauri::command]
pub async fn toggle_account_enabled(
    app: AppHandle,
    engine: State<'_, AppEngine>,
    account_id: String,
    enabled: Option<bool>,
) -> Result<AppStatePayload, String> {
    let payload = engine.toggle_account_enabled(&account_id, enabled).await?;
    broadcast_state_and_notify(&app, &engine, &payload, &[]);
    Ok(payload)
}

#[tauri::command]
pub async fn reorder_accounts(
    app: AppHandle,
    engine: State<'_, AppEngine>,
    ordered_ids: Vec<String>,
) -> Result<AppStatePayload, String> {
    let payload = engine.reorder_accounts(&ordered_ids).await?;
    broadcast_state_and_notify(&app, &engine, &payload, &[]);
    Ok(payload)
}

#[tauri::command]
pub async fn update_manual_usage(
    app: AppHandle,
    engine: State<'_, AppEngine>,
    account_id: String,
    updates: Vec<ManualWindowUpdate>,
) -> Result<AppStatePayload, String> {
    let payload = engine.update_manual_usage(&account_id, &updates).await?;
    broadcast_state_and_notify(&app, &engine, &payload, &[]);
    Ok(payload)
}

#[tauri::command]
pub async fn test_connection(
    engine: State<'_, AppEngine>,
    account: AgentAccount,
) -> Result<TestConnectionResult, String> {
    Ok(engine.test_connection(&account).await)
}

#[tauri::command]
pub async fn scan_agents(engine: State<'_, AppEngine>) -> Result<Vec<DetectionEntry>, String> {
    Ok(engine.scan_agents().await)
}

#[tauri::command]
pub async fn get_history(
    engine: State<'_, AppEngine>,
    account_id: String,
) -> Result<Vec<HistoryPoint>, String> {
    engine.get_history(&account_id).await
}

#[tauri::command]
pub async fn get_diagnostics(
    engine: State<'_, AppEngine>,
    account_id: String,
) -> Result<String, String> {
    engine.get_diagnostics(&account_id).await
}

#[tauri::command]
pub async fn save_settings(
    app: AppHandle,
    engine: State<'_, AppEngine>,
    settings: AppSettings,
) -> Result<AppStatePayload, String> {
    let payload = engine.save_settings(settings).await?;
    broadcast_state_and_notify(&app, &engine, &payload, &[]);
    Ok(payload)
}

#[tauri::command]
pub async fn reset_settings(
    app: AppHandle,
    engine: State<'_, AppEngine>,
) -> Result<AppStatePayload, String> {
    let payload = engine.reset_settings().await?;
    broadcast_state_and_notify(&app, &engine, &payload, &[]);
    Ok(payload)
}

#[tauri::command]
pub async fn export_backup(engine: State<'_, AppEngine>) -> Result<String, String> {
    engine.export_backup().await
}

#[tauri::command]
pub async fn import_backup(
    app: AppHandle,
    engine: State<'_, AppEngine>,
    json: String,
) -> Result<AppStatePayload, String> {
    let payload = engine.import_backup(&json).await?;
    broadcast_state_and_notify(&app, &engine, &payload, &[]);
    Ok(payload)
}

#[tauri::command]
pub async fn export_history_csv(engine: State<'_, AppEngine>) -> Result<String, String> {
    engine.export_history_csv().await
}

#[tauri::command]
pub async fn clear_history(
    app: AppHandle,
    engine: State<'_, AppEngine>,
) -> Result<AppStatePayload, String> {
    let payload = engine.clear_history().await?;
    broadcast_state_and_notify(&app, &engine, &payload, &[]);
    Ok(payload)
}

#[tauri::command]
pub async fn send_test_notification(app: AppHandle) -> Result<(), String> {
    app.notification()
        .builder()
        .title("Cupo")
        .body("Notifications are active. Cupo will alert you on warning thresholds, resets, and pace warnings.")
        .show()
        .map_err(|e| format!("Could not send notification: {e}"))
}

#[tauri::command]
pub async fn open_data_folder(app: AppHandle, engine: State<'_, AppEngine>) -> Result<(), String> {
    let dir = engine.data_dir();
    if !dir.exists() && !engine.is_demo() {
        std::fs::create_dir_all(dir).map_err(|e| format!("Could not create data folder: {e}"))?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let _ = std::fs::set_permissions(dir, std::fs::Permissions::from_mode(0o700));
        }
    }
    let path_str = dir.to_string_lossy().to_string();
    app.opener()
        .open_path(path_str, None::<&str>)
        .map_err(|e| format!("Could not open data folder: {e}"))
}

/// Validates that an external URL is strictly HTTPS with no embedded credentials.
pub fn validate_external_https_url(raw: &str) -> Result<String, String> {
    let parsed = Url::parse(raw.trim()).map_err(|_| "Invalid external URL.".to_string())?;
    if parsed.scheme() != "https" {
        return Err("Cupo only opens HTTPS links.".to_string());
    }
    if !parsed.username().is_empty() || parsed.password().is_some() {
        return Err("External URL must not contain credentials.".to_string());
    }
    if parsed.host_str().is_none_or(|h| h.is_empty()) {
        return Err("External URL must include a host.".to_string());
    }
    Ok(parsed.to_string())
}

#[tauri::command]
pub async fn open_external_url(app: AppHandle, url: String) -> Result<(), String> {
    let safe_url = validate_external_https_url(&url)?;
    app.opener()
        .open_url(safe_url, None::<&str>)
        .map_err(|e| format!("Could not open URL: {e}"))
}

#[tauri::command]
pub async fn open_main_window(
    app: AppHandle,
    account_id: Option<String>,
    open_settings: Option<bool>,
) -> Result<(), String> {
    popover::show_main_window(&app, account_id, open_settings.unwrap_or(false));
    Ok(())
}

#[tauri::command]
pub async fn quit_app(app: AppHandle, engine: State<'_, AppEngine>) -> Result<(), String> {
    engine.mark_quitting();
    app.exit(0);
    Ok(())
}

#[tauri::command]
pub async fn get_ai_rewire_status(
    engine: State<'_, AppEngine>,
) -> Result<AiRewireStatusDto, String> {
    Ok(engine.ai_rewire_status().await)
}

#[tauri::command]
pub async fn run_ai_rewire(
    app: AppHandle,
    engine: State<'_, AppEngine>,
) -> Result<AiRewireStatusDto, String> {
    let mut starting = engine.ai_rewire_status().await;
    if starting.available {
        starting.running = true;
        let _ = app.emit("cupo://ai-rewire-updated", &starting);
    }
    let result = engine.run_ai_rewire().await;
    if let Ok(ref dto) = result {
        let _ = app.emit("cupo://ai-rewire-updated", dto);
    } else {
        let fallback = engine.ai_rewire_status().await;
        let _ = app.emit("cupo://ai-rewire-updated", &fallback);
    }
    result
}

#[tauri::command]
pub async fn ai_rewire_status(engine: State<'_, AppEngine>) -> Result<AiRewireStatusDto, String> {
    Ok(engine.ai_rewire_status().await)
}

#[tauri::command]
pub async fn ai_rewire_action(
    app: AppHandle,
    engine: State<'_, AppEngine>,
    request: AiRewireActionRequest,
) -> Result<AiRewireStatusDto, String> {
    let res = engine.ai_rewire_action(request).await;
    if let Ok(ref dto) = res {
        let _ = app.emit("cupo://ai-rewire-updated", dto);
    }
    res
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn external_url_guard_accepts_https_and_rejects_unsafe_schemes() {
        assert!(validate_external_https_url("https://claude.ai/settings/usage").is_ok());
        assert!(validate_external_https_url("http://example.com").is_err());
        assert!(validate_external_https_url("file:///etc/passwd").is_err());
        assert!(validate_external_https_url("javascript:alert(1)").is_err());
        assert!(validate_external_https_url("https://user:pass@example.com").is_err());
    }
}

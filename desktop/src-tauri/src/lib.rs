//! Cupo Tauri v2 Desktop Shell library entrypoint.

pub mod autostart;
pub mod cli;
pub mod commands;
pub mod popover;
pub mod state;
pub mod theme_watch;
pub mod tray;

use std::time::Duration;

use tauri::{Manager, WindowEvent};

use crate::cli::CliOptions;
use crate::state::AppEngine;

/// Starts the Cupo Tauri v2 desktop application with single-instance IPC, live ring-gauge tray,
/// floating 360x540 popover, background refresh scheduler, OS notifications, and Omarchy theme watch.
pub fn run() {
    let cli_opts = CliOptions::from_env();
    let engine = AppEngine::initialize(cli_opts.demo, cli_opts.data_dir.as_deref());
    let startup_opts = cli_opts.clone();

    tauri::Builder::default()
        .manage(engine)
        .plugin(tauri_plugin_single_instance::init(|app, argv, _cwd| {
            let incoming = CliOptions::parse_args(argv.iter().skip(1));
            if incoming.toggle_popover {
                popover::toggle_popover(app, None);
            } else if incoming.popover {
                popover::show_popover(app, None);
            } else if !incoming.tray {
                popover::show_main_window(app, None, false);
            }
        }))
        .plugin(tauri_plugin_notification::init())
        .plugin(tauri_plugin_opener::init())
        .setup(move |app| {
            let handle = app.handle().clone();

            // Build initial tray icon + right-click menu.
            let initial_tray = tauri::async_runtime::block_on(async {
                let st = handle.state::<AppEngine>();
                st.tray_summary().await
            });
            if let Err(err) = tray::setup_tray(&handle, &initial_tray) {
                eprintln!("cupo: system tray setup unavailable: {err}");
            }

            // Pre-create hidden 360x540 floating popover window so Hyprland/tray toggling is instant.
            let _ = popover::ensure_popover_window(&handle);

            // Hide main window to tray on close unless the user explicitly chooses Quit Cupo.
            if let Some(main_win) = app.get_webview_window(popover::MAIN_WINDOW_LABEL) {
                let app_handle = handle.clone();
                let win_clone = main_win.clone();
                main_win.on_window_event(move |event| {
                    if let WindowEvent::CloseRequested { api, .. } = event {
                        let quitting = app_handle
                            .try_state::<AppEngine>()
                            .is_some_and(|e| e.is_quitting());
                        if !quitting {
                            api.prevent_close();
                            let _ = win_clone.hide();
                        }
                    }
                });
            }

            // Apply initial window visibility according to CLI flags (`--tray`, `--popover`, default).
            if startup_opts.toggle_popover || startup_opts.popover {
                popover::show_popover(&handle, None);
            } else if !startup_opts.tray {
                popover::show_main_window(&handle, None, false);
            }

            // Spawn background refresh loop respecting `settings.refreshIntervalSeconds`.
            spawn_refresh_loop(handle.clone());

            // Spawn live Omarchy / Daemonarchy theme watcher on Linux & FreeBSD (`cupo://omarchy-theme-changed`).
            theme_watch::spawn_omarchy_watcher(handle);

            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            commands::get_state,
            commands::refresh_all,
            commands::refresh_account,
            commands::save_account,
            commands::delete_account,
            commands::duplicate_account,
            commands::toggle_account_enabled,
            commands::reorder_accounts,
            commands::update_manual_usage,
            commands::test_connection,
            commands::scan_agents,
            commands::get_history,
            commands::get_diagnostics,
            commands::save_settings,
            commands::reset_settings,
            commands::export_backup,
            commands::import_backup,
            commands::export_history_csv,
            commands::clear_history,
            commands::send_test_notification,
            commands::open_data_folder,
            commands::open_external_url,
            commands::open_main_window,
            commands::quit_app,
            commands::get_ai_rewire_status,
            commands::run_ai_rewire,
            commands::ai_rewire_status,
            commands::ai_rewire_action,
        ])
        .run(tauri::generate_context!())
        .expect("error while running Cupo desktop application");
}

fn spawn_refresh_loop(app: tauri::AppHandle) {
    tauri::async_runtime::spawn(async move {
        // Brief startup delay so windows finish mounting before initial live refresh.
        tokio::time::sleep(Duration::from_secs(2)).await;

        if let Some(engine) = app.try_state::<AppEngine>() {
            if !engine.is_demo() {
                let (payload, events) = engine.refresh_all().await;
                commands::broadcast_state_and_notify(&app, &engine, &payload, &events);
            }
        }

        while let Some(engine) = app.try_state::<AppEngine>() {
            let secs = engine.effective_refresh_interval_secs().await;
            let sleep_fut = tokio::time::sleep(Duration::from_secs(u64::from(secs)));
            let wake_triggered = tokio::select! {
                () = sleep_fut => false,
                () = engine.refresh_notify().notified() => true,
            };
            if wake_triggered {
                // Settings interval changed; re-arm loop with updated interval.
                continue;
            }
            if engine.is_quitting() {
                break;
            }
            let (payload, events) = engine.refresh_all().await;
            commands::broadcast_state_and_notify(&app, &engine, &payload, &events);
        }
    });
}

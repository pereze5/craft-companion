mod commands;
mod db;

use tauri::Manager;

/// Start full-screen on the cyberdeck, windowed elsewhere.
///
/// * `--fullscreen` always starts full-screen (used by the autostart entry).
/// * `--windowed` always starts in a normal window.
/// * Otherwise: full-screen when the screen is small (600 logical px tall or
///   less), e.g. the 800x480 cyberdeck display, and windowed on a laptop.
///
/// F11 toggles full-screen at any time (handled in `+layout.svelte`).
fn apply_startup_fullscreen(app: &tauri::App) {
    let Some(window) = app.get_webview_window("main") else {
        return;
    };

    let args: Vec<String> = std::env::args().collect();
    let force_windowed = args.iter().any(|a| a == "--windowed");
    let force_fullscreen = args.iter().any(|a| a == "--fullscreen");

    let small_screen = window
        .current_monitor()
        .ok()
        .flatten()
        .or_else(|| window.primary_monitor().ok().flatten())
        .map(|monitor| {
            let height = monitor.size().height as f64 / monitor.scale_factor();
            height <= 600.0
        })
        .unwrap_or(false);

    if !force_windowed && (force_fullscreen || small_screen) {
        if let Err(e) = window.set_fullscreen(true) {
            eprintln!("Could not switch to full-screen: {e}");
        }
    }
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_dialog::init())
        .setup(|app| {
            apply_startup_fullscreen(app);

            let app_handle = app.handle().clone();

            tauri::async_runtime::block_on(async move {
                let pool = db::init_db(&app_handle).await;
                app_handle.manage(pool);
            });

            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            commands::create_project,
            commands::list_projects,
            commands::set_active_project,
            commands::get_active_project,
            commands::create_counter,
            commands::list_counters,
            commands::increment_counter,
            commands::start_session,
            commands::end_session,
            commands::list_sessions,
            commands::add_pattern,
            commands::list_patterns,
            commands::delete_pattern,
            commands::add_inventory_item,
            commands::list_inventory_items,
            commands::delete_inventory_item,
            commands::link_inventory_to_project,
            commands::list_project_inventory,
            commands::remove_project_inventory_link,
            commands::update_project,
            commands::delete_project,
            commands::update_counter,
            commands::delete_counter,
            commands::update_inventory_item,
            commands::update_project_inventory_link,
            commands::get_shopping_list,
            commands::update_pattern_metadata,
            commands::update_session_notes,
            commands::export_mobile_data,
            commands::import_mobile_data,
        ])
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}
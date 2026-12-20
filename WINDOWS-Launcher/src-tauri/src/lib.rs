mod models;
mod protection;
mod updater;
mod window_title_mod;
mod windows_ops;

use chrono::Local;
use models::{
    CompletedEvent, FileManifestJson, InitialLauncherPayload, LauncherMetaJson, LauncherSettings,
    LogLine, OtClientConfigJson, PROFILES, ProtectionRuleSet, ProtectionState, RunningCounts,
    ServerRuntimeState, ServerStateEvent, UpdateProgressPayload, VersionStateJson, profile_by_id,
};
use protection::{ProtectionMatcher, ensure_protection_files, save_local_rules};
use reqwest::Client;
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tauri::{AppHandle, Emitter, LogicalSize, Manager, Size, State};
use tauri_plugin_opener::OpenerExt;
use updater::{
    build_http_client, compute_needed_entries, fetch_gzip_manifest, fetch_launcher_config,
    run_delta_update, run_full_zip_fallback, sanitize_folder_name,
};
use window_title_mod::sync_window_title_mod;
use windows_ops::{
    count_running_clients, execute_full_uninstall_windows, is_dir_writable,
    open_file_default_editor, open_in_file_manager, resolve_portable_root,
    spawn_relaunch_watcher_windows, spawn_windows_client,
};

const SETTINGS_FILENAME: &str = "launcher_settings.json";
const META_FILENAME: &str = "launcher_meta.json";
const MAX_LOGS: usize = 250;

struct SharedRuntime {
    portable_root: PathBuf,
    http: Client,
    settings: Mutex<LauncherSettings>,
    states: Mutex<HashMap<String, ServerRuntimeState>>,
    remote_configs: Mutex<HashMap<String, OtClientConfigJson>>,
    remote_manifests: Mutex<HashMap<String, FileManifestJson>>,
    protection: Mutex<ProtectionState>,
    running_counts: Mutex<RunningCounts>,
    logs: Mutex<Vec<LogLine>>,
    next_log_id: AtomicU64,
    is_busy: AtomicBool,
    cancel_flag: Arc<AtomicBool>,
}

impl SharedRuntime {
    fn new() -> Self {
        let portable_root = resolve_portable_root();
        let http = build_http_client().expect("Failed to create HTTP client");
        let settings = load_settings(&portable_root);
        let protection = ensure_protection_files(&portable_root);

        let mut states = HashMap::new();
        for prof in &PROFILES {
            let mut st = ServerRuntimeState::initial(prof);
            let (local_ver, updated_at) = load_local_version(&portable_root, prof.id, prof.state_file_name);
            let dir = portable_root.join(prof.default_folder_name);
            st.local_version = local_ver;
            st.last_updated_text = updated_at;
            st.has_client_files = dir.join("init.lua").is_file();
            st.has_executable = dir.join(prof.default_executable).is_file();
            st.recompute_needs_update();
            states.insert(prof.id.to_string(), st);
        }

        let rt = Self {
            portable_root,
            http,
            settings: Mutex::new(settings),
            states: Mutex::new(states),
            remote_configs: Mutex::new(HashMap::new()),
            remote_manifests: Mutex::new(HashMap::new()),
            protection: Mutex::new(protection),
            running_counts: Mutex::new(RunningCounts::default()),
            logs: Mutex::new(Vec::new()),
            next_log_id: AtomicU64::new(1),
            is_busy: AtomicBool::new(false),
            cancel_flag: Arc::new(AtomicBool::new(false)),
        };

        rt.push_log_internal(
            None,
            format!(
                "XXXOTS Native Windows Launcher v3.0 (TRYB PORTABLE • {})",
                rt.portable_root.display()
            ),
        );
        rt.sync_all_window_title_mods(None);
        rt
    }

    fn push_log_internal(&self, app: Option<&AppHandle>, msg: String) {
        let ts = Local::now().format("%H:%M:%S");
        let id = self.next_log_id.fetch_add(1, Ordering::Relaxed);
        let line = LogLine {
            id,
            text: format!("[{}] {}", ts, msg),
        };
        if let Ok(mut logs) = self.logs.lock() {
            logs.push(line.clone());
            if logs.len() > MAX_LOGS {
                let drop_count = logs.len() - MAX_LOGS;
                logs.drain(0..drop_count);
            }
        }
        if let Some(handle) = app {
            let _ = handle.emit("launcher:log", line);
        }
    }

    fn folder_for(&self, server_id: &str) -> PathBuf {
        let fallback = profile_by_id(server_id)
            .map(|p| p.default_folder_name)
            .unwrap_or("XXXOTS-OTClient");
        let name = self
            .states
            .lock()
            .ok()
            .and_then(|s| s.get(server_id).map(|st| st.folder_name.clone()))
            .unwrap_or_else(|| fallback.to_string());
        self.portable_root.join(name)
    }

    fn executable_for(&self, server_id: &str) -> String {
        let fallback = profile_by_id(server_id)
            .map(|p| p.default_executable)
            .unwrap_or("XXXOTS-OTClient.exe");
        self.states
            .lock()
            .ok()
            .and_then(|s| s.get(server_id).map(|st| st.executable_name.clone()))
            .unwrap_or_else(|| fallback.to_string())
    }

    fn emit_server_state(&self, app: &AppHandle, server_id: &str, state: ServerRuntimeState) {
        if let Ok(mut map) = self.states.lock() {
            map.insert(server_id.to_string(), state.clone());
        }
        let _ = app.emit(
            "launcher:state",
            ServerStateEvent {
                server_id: server_id.to_string(),
                state,
            },
        );
    }

    fn current_matcher(&self) -> Arc<ProtectionMatcher> {
        let prot = ensure_protection_files(&self.portable_root);
        if let Ok(mut guard) = self.protection.lock() {
            *guard = prot.clone();
        }
        Arc::new(ProtectionMatcher::compile(&prot.defaults, &prot.local))
    }

    fn sync_window_title_mod_for(&self, app: Option<&AppHandle>, server_id: &str) {
        let Some(prof) = profile_by_id(server_id) else {
            return;
        };
        let enabled = self
            .settings
            .lock()
            .map(|s| s.custom_window_title)
            .unwrap_or(true);
        let dir = self.folder_for(server_id);
        if let Err(err) = sync_window_title_mod(&dir, prof.display_name, enabled) {
            self.push_log_internal(
                app,
                format!("OSTRZEŻENIE moda tytułu okna ({}): {}", prof.title, err),
            );
        }
    }

    fn sync_all_window_title_mods(&self, app: Option<&AppHandle>) {
        for prof in &PROFILES {
            self.sync_window_title_mod_for(app, prof.id);
        }
    }
}

fn load_settings(root: &Path) -> LauncherSettings {
    let path = root.join(SETTINGS_FILENAME);
    fs::read_to_string(path)
        .ok()
        .and_then(|s| serde_json::from_str::<LauncherSettings>(&s).ok())
        .unwrap_or_default()
}

fn save_settings_disk(root: &Path, settings: &LauncherSettings) -> Result<(), String> {
    let path = root.join(SETTINGS_FILENAME);
    let json = serde_json::to_string_pretty(settings)
        .map_err(|e| format!("Błąd serializacji ustawień: {}", e))?;
    fs::write(path, json).map_err(|e| format!("Błąd zapisu launcher_settings.json: {}", e))
}

fn load_meta(root: &Path) -> LauncherMetaJson {
    let path = root.join(META_FILENAME);
    fs::read_to_string(path)
        .ok()
        .and_then(|s| serde_json::from_str::<LauncherMetaJson>(&s).ok())
        .unwrap_or_default()
}

fn save_meta(root: &Path, meta: &LauncherMetaJson) {
    let path = root.join(META_FILENAME);
    if let Ok(json) = serde_json::to_string_pretty(meta) {
        let _ = fs::write(path, json);
    }
}

fn load_local_version(root: &Path, server_id: &str, state_file: &str) -> (String, String) {
    let path = root.join(state_file);
    let parsed = fs::read_to_string(path)
        .ok()
        .and_then(|s| serde_json::from_str::<VersionStateJson>(&s).ok());
    let meta = load_meta(root);

    let ver = parsed
        .as_ref()
        .map(|v| v.version.clone())
        .filter(|v| !v.is_empty())
        .unwrap_or_else(|| "brak".to_string());

    let updated_at = parsed
        .and_then(|v| v.updated_at)
        .or_else(|| meta.last_updated.get(server_id).cloned())
        .unwrap_or_else(|| "—".to_string());

    (ver, updated_at)
}

fn save_local_version(root: &Path, server_id: &str, state_file: &str, version: &str) -> String {
    let now_str = Local::now().format("%Y-%m-%d %H:%M").to_string();
    let payload = VersionStateJson {
        version: version.to_string(),
        updated_at: Some(now_str.clone()),
    };
    if let Ok(json) = serde_json::to_string_pretty(&payload) {
        let _ = fs::write(root.join(state_file), json);
    }
    let mut meta = load_meta(root);
    meta.last_updated
        .insert(server_id.to_string(), now_str.clone());
    save_meta(root, &meta);
    now_str
}

#[tauri::command]
fn get_initial_state(state: State<'_, Arc<SharedRuntime>>) -> InitialLauncherPayload {
    let settings = state
        .settings
        .lock()
        .map(|g| g.clone())
        .unwrap_or_default();
    let states = state.states.lock().map(|g| g.clone()).unwrap_or_default();
    let running_counts = state
        .running_counts
        .lock()
        .map(|g| g.clone())
        .unwrap_or_default();
    let protection = state
        .protection
        .lock()
        .map(|g| g.clone())
        .unwrap_or_else(|_| ensure_protection_files(&state.portable_root));
    let logs = state.logs.lock().map(|g| g.clone()).unwrap_or_default();

    InitialLauncherPayload {
        portable_root: state.portable_root.to_string_lossy().to_string(),
        is_writable: is_dir_writable(&state.portable_root),
        settings,
        states,
        running_counts,
        protection,
        logs,
    }
}

#[tauri::command]
async fn refresh_all(app: AppHandle, state: State<'_, Arc<SharedRuntime>>) -> Result<(), String> {
    let rt = state.inner().clone();
    for prof in &PROFILES {
        let app_c = app.clone();
        let rt_c = rt.clone();
        let prof_copy = *prof;

        tokio::spawn(async move {
            let mut st = rt_c
                .states
                .lock()
                .ok()
                .and_then(|m| m.get(prof_copy.id).cloned())
                .unwrap_or_else(|| ServerRuntimeState::initial(&prof_copy));
            st.is_checking = true;
            st.error_text = None;
            rt_c.emit_server_state(&app_c, prof_copy.id, st.clone());

            match fetch_launcher_config(&rt_c.http, prof_copy.launcher_json_url).await {
                Ok(otc) => {
                    let folder_name = sanitize_folder_name(
                        otc.folder.as_deref(),
                        prof_copy.default_folder_name,
                    );
                    let exe_name = sanitize_folder_name(
                        otc.executable.as_deref(),
                        prof_copy.default_executable,
                    );
                    let dest_root = rt_c.portable_root.join(&folder_name);
                    let (local_ver, updated_at) = load_local_version(
                        &rt_c.portable_root,
                        prof_copy.id,
                        prof_copy.state_file_name,
                    );
                    let has_files = dest_root.join("init.lua").is_file();
                    let has_exe = dest_root.join(&exe_name).is_file();

                    let mut delta_count = 0usize;
                    let mut delta_bytes = 0u64;

                    if let Some(ref files_url) = otc.files_url {
                        match fetch_gzip_manifest(
                            &rt_c.http,
                            files_url,
                            otc.files_sha256.as_deref(),
                        )
                        .await
                        {
                            Ok(manifest) => {
                                let matcher = rt_c.current_matcher();
                                if !has_files || !has_exe {
                                    delta_count = manifest.files.len();
                                    delta_bytes = manifest.files.iter().map(|f| f.c).sum();
                                } else {
                                    let dest_c = dest_root.clone();
                                    let man_c = manifest.clone();
                                    let mat_c = matcher.clone();
                                    let cancel_dummy = AtomicBool::new(false);
                                    if let Ok((needed, _)) = tokio::task::spawn_blocking(move || {
                                        compute_needed_entries(&man_c, &dest_c, &mat_c, &cancel_dummy)
                                    })
                                    .await
                                    {
                                        delta_count = needed.len();
                                        delta_bytes = needed.iter().map(|f| f.c).sum();
                                    }
                                }
                                if let Ok(mut mm) = rt_c.remote_manifests.lock() {
                                    mm.insert(prof_copy.id.to_string(), manifest);
                                }
                            }
                            Err(err) => {
                                rt_c.push_log_internal(
                                    Some(&app_c),
                                    format!("OSTRZEŻENIE manifestu ({}): {}", prof_copy.title, err),
                                );
                            }
                        }
                    }

                    if let Ok(mut rc) = rt_c.remote_configs.lock() {
                        rc.insert(prof_copy.id.to_string(), otc.clone());
                    }

                    st.local_version = local_ver;
                    st.last_updated_text = updated_at;
                    st.remote_version = Some(otc.version.clone());
                    st.remote_size_mb = otc.size_mb;
                    st.folder_name = folder_name;
                    st.executable_name = exe_name;
                    st.has_client_files = has_files;
                    st.has_executable = has_exe;
                    st.delta_files_count = delta_count;
                    st.delta_download_bytes = delta_bytes;
                    st.is_checking = false;
                    st.error_text = None;
                    st.recompute_needs_update();

                    rt_c.emit_server_state(&app_c, prof_copy.id, st);
                    if delta_count > 0 {
                        rt_c.push_log_internal(
                            Some(&app_c),
                            format!(
                                "{}: v{} • do pobrania {} plików ({:.2} MB)",
                                prof_copy.title,
                                otc.version,
                                delta_count,
                                delta_bytes as f64 / 1_048_576.0
                            ),
                        );
                    } else {
                        rt_c.push_log_internal(
                            Some(&app_c),
                            format!(
                                "{}: aktualny (v{}, całość ~{} MB)",
                                prof_copy.title,
                                otc.version,
                                otc.size_mb.unwrap_or(0)
                            ),
                        );
                    }
                }
                Err(err) => {
                    rt_c.push_log_internal(
                        Some(&app_c),
                        format!("BŁĄD ({}): {}", prof_copy.title, err),
                    );
                    st.is_checking = false;
                    st.error_text = Some("Błąd sieci".to_string());
                    rt_c.emit_server_state(&app_c, prof_copy.id, st);
                }
            }
        });
    }
    Ok(())
}

#[tauri::command]
async fn start_update(
    app: AppHandle,
    state: State<'_, Arc<SharedRuntime>>,
    server_id: String,
) -> Result<(), String> {
    let prof = profile_by_id(&server_id).ok_or_else(|| "Nieznany serwer".to_string())?;
    let rt = state.inner().clone();

    if rt
        .is_busy
        .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
        .is_err()
    {
        rt.push_log_internal(Some(&app), "Inna operacja w toku — spróbuj za chwilę.".to_string());
        return Ok(());
    }

    // Refuse update while this server's client is running
    let running_now = rt
        .running_counts
        .lock()
        .map(|c| if server_id == "ultra" { c.ultra } else { c.long })
        .unwrap_or(0);
    if running_now > 0 {
        rt.is_busy.store(false, Ordering::SeqCst);
        rt.push_log_internal(
            Some(&app),
            format!(
                "OTClient ({}) jest uruchomiony. Zamknij wszystkie okna gry i spróbuj ponownie.",
                prof.title
            ),
        );
        return Ok(());
    }

    rt.cancel_flag.store(false, Ordering::SeqCst);
    let sid = server_id.clone();

    tokio::spawn(async move {
        let emit_prog = |busy: bool, val: f64, done: u64, total: u64, speed: f64, label: String| {
            let _ = app.emit(
                "launcher:progress",
                UpdateProgressPayload {
                    server_id: sid.clone(),
                    is_busy: busy,
                    progress_value: val,
                    downloaded_bytes: done,
                    total_bytes: total,
                    speed_m_bps: speed,
                    label,
                },
            );
        };

        emit_prog(true, 0.0, 0, 0, 0.0, "Analiza różnic (.files.gz)...".to_string());

        let otc = match rt.remote_configs.lock().ok().and_then(|m| m.get(&sid).cloned()) {
            Some(c) => c,
            None => match fetch_launcher_config(&rt.http, prof.launcher_json_url).await {
                Ok(c) => c,
                Err(e) => {
                    rt.push_log_internal(Some(&app), format!("BŁĄD ({}): {}", prof.title, e));
                    emit_prog(false, 0.0, 0, 0, 0.0, String::new());
                    rt.is_busy.store(false, Ordering::SeqCst);
                    return;
                }
            },
        };

        let cached_manifest = rt
            .remote_manifests
            .lock()
            .ok()
            .and_then(|m| m.get(&sid).cloned());

        let manifest_opt = match cached_manifest {
            Some(m) => Some(m),
            None => match otc.files_url.as_deref() {
                Some(furl) => match fetch_gzip_manifest(&rt.http, furl, otc.files_sha256.as_deref()).await {
                    Ok(m) => Some(m),
                    Err(e) => {
                        rt.push_log_internal(
                            Some(&app),
                            format!(
                                "OSTRZEŻENIE manifestu ({}): {} — przełączam na pełną paczkę ZIP...",
                                prof.title, e
                            ),
                        );
                        None
                    }
                },
                None => {
                    rt.push_log_internal(
                        Some(&app),
                        format!(
                            "Brak filesUrl dla {} — przełączam na pełną paczkę ZIP...",
                            prof.title
                        ),
                    );
                    None
                }
            },
        };

        let dest_root = rt.folder_for(&sid);
        let matcher = rt.current_matcher();

        let result = if let Some(manifest) = manifest_opt {
            let app_prog = app.clone();
            let sid_prog = sid.clone();
            let app_log = app.clone();
            let rt_log = rt.clone();

            let delta_res = run_delta_update(
                &rt.http,
                &otc,
                &manifest,
                &dest_root,
                matcher.clone(),
                rt.cancel_flag.clone(),
                move |frac, done, total, speed, label| {
                    let _ = app_prog.emit(
                        "launcher:progress",
                        UpdateProgressPayload {
                            server_id: sid_prog.clone(),
                            is_busy: true,
                            progress_value: frac,
                            downloaded_bytes: done,
                            total_bytes: total,
                            speed_m_bps: speed,
                            label,
                        },
                    );
                },
                move |msg| {
                    rt_log.push_log_internal(Some(&app_log), msg);
                },
            )
            .await;

            match delta_res {
                Ok(stats) => Ok(stats),
                Err(e) if e == "CANCELLED" || e.contains("Nie można podmienić pliku") => Err(e),
                Err(e) => {
                    rt.push_log_internal(
                        Some(&app),
                        format!(
                            "Delta nie powiodła się ({}): {} — przełączam na pełną paczkę ZIP...",
                            prof.title, e
                        ),
                    );
                    let app_fb = app.clone();
                    let sid_fb = sid.clone();
                    run_full_zip_fallback(
                        &rt.http,
                        &otc,
                        &dest_root,
                        matcher,
                        rt.cancel_flag.clone(),
                        move |frac, done, total, speed, label| {
                            let _ = app_fb.emit(
                                "launcher:progress",
                                UpdateProgressPayload {
                                    server_id: sid_fb.clone(),
                                    is_busy: true,
                                    progress_value: frac,
                                    downloaded_bytes: done,
                                    total_bytes: total,
                                    speed_m_bps: speed,
                                    label,
                                },
                            );
                        },
                    )
                    .await
                }
            }
        } else {
            let app_fb = app.clone();
            let sid_fb = sid.clone();
            run_full_zip_fallback(
                &rt.http,
                &otc,
                &dest_root,
                matcher,
                rt.cancel_flag.clone(),
                move |frac, done, total, speed, label| {
                    let _ = app_fb.emit(
                        "launcher:progress",
                        UpdateProgressPayload {
                            server_id: sid_fb.clone(),
                            is_busy: true,
                            progress_value: frac,
                            downloaded_bytes: done,
                            total_bytes: total,
                            speed_m_bps: speed,
                            label,
                        },
                    );
                },
            )
            .await
        };

        match result {
            Ok(stats) => {
                let updated_at = save_local_version(
                    &rt.portable_root,
                    &sid,
                    prof.state_file_name,
                    &otc.version,
                );
                let exe_name = rt.executable_for(&sid);
                let mut st = rt
                    .states
                    .lock()
                    .ok()
                    .and_then(|m| m.get(&sid).cloned())
                    .unwrap_or_else(|| ServerRuntimeState::initial(prof));
                st.local_version = otc.version.clone();
                st.last_updated_text = updated_at;
                st.has_client_files = dest_root.join("init.lua").is_file();
                st.has_executable = dest_root.join(&exe_name).is_file();
                st.delta_files_count = 0;
                st.delta_download_bytes = 0;
                st.error_text = None;
                st.recompute_needs_update();
                rt.sync_window_title_mod_for(Some(&app), &sid);
                rt.emit_server_state(&app, &sid, st);

                rt.push_log_internal(
                    Some(&app),
                    format!(
                        "SUKCES ({} v{}): zapisano {} plików, usunięto {}, chronionych pominięto {} ({:.2} MB).",
                        prof.title,
                        otc.version,
                        stats.written_files,
                        stats.removed_files,
                        stats.skipped_protected,
                        stats.downloaded_bytes as f64 / 1_048_576.0
                    ),
                );
                let _ = app.emit(
                    "launcher:completed",
                    CompletedEvent {
                        server_id: sid.clone(),
                    },
                );
            }
            Err(e) if e == "CANCELLED" => {
                rt.push_log_internal(
                    Some(&app),
                    format!("Aktualizacja {} została anulowana.", prof.title),
                );
            }
            Err(e) => {
                rt.push_log_internal(
                    Some(&app),
                    format!("BŁĄD aktualizacji {}: {}", prof.title, e),
                );
            }
        }

        emit_prog(false, 0.0, 0, 0, 0.0, String::new());
        rt.is_busy.store(false, Ordering::SeqCst);
    });

    Ok(())
}

#[tauri::command]
fn cancel_update(state: State<'_, Arc<SharedRuntime>>) {
    state.cancel_flag.store(true, Ordering::SeqCst);
}

#[tauri::command]
fn launch_client(
    app: AppHandle,
    state: State<'_, Arc<SharedRuntime>>,
    server_id: String,
) -> Result<(), String> {
    let prof = profile_by_id(&server_id).ok_or_else(|| "Nieznany serwer".to_string())?;
    let folder = state.folder_for(&server_id);
    let exe_name = state.executable_for(&server_id);

    state.sync_window_title_mod_for(Some(&app), &server_id);
    spawn_windows_client(&folder, &exe_name)?;
    state.push_log_internal(
        Some(&app),
        format!("Uruchomiono {} ({}).", prof.title, exe_name),
    );

    let settings = state
        .settings
        .lock()
        .map(|s| s.clone())
        .unwrap_or_default();

    if settings.auto_close_on_play {
        if settings.relaunch_on_clients_closed {
            let client_paths: Vec<PathBuf> = PROFILES
                .iter()
                .map(|p| state.folder_for(p.id).join(state.executable_for(p.id)))
                .collect();
            let _ = spawn_relaunch_watcher_windows(&state.portable_root, &client_paths);
        }
        app.exit(0);
    }

    Ok(())
}

#[tauri::command]
async fn repair_executable(
    app: AppHandle,
    state: State<'_, Arc<SharedRuntime>>,
    server_id: String,
) -> Result<(), String> {
    let prof = profile_by_id(&server_id).ok_or_else(|| "Nieznany serwer".to_string())?;
    if state.is_busy.load(Ordering::SeqCst) {
        state.push_log_internal(Some(&app), "Inna operacja w toku — spróbuj za chwilę.".to_string());
        return Ok(());
    }
    let running_now = state
        .running_counts
        .lock()
        .map(|c| if server_id == "ultra" { c.ultra } else { c.long })
        .unwrap_or(0);
    if running_now > 0 {
        state.push_log_internal(
            Some(&app),
            format!(
                "Nie można naprawić {} — najpierw zamknij wszystkie otwarte okna gry.",
                prof.title
            ),
        );
        return Ok(());
    }

    if let Ok(mut rc) = state.remote_configs.lock() {
        rc.remove(&server_id);
    }
    if let Ok(mut rm) = state.remote_manifests.lock() {
        rm.remove(&server_id);
    }
    state.push_log_internal(
        Some(&app),
        format!("Napraw .exe: weryfikacja SHA-256 i naprawa plików dla {}...", prof.title),
    );
    start_update(app, state, server_id).await
}

#[tauri::command]
fn open_server_folder(
    state: State<'_, Arc<SharedRuntime>>,
    server_id: String,
) -> Result<(), String> {
    let dir = state.folder_for(&server_id);
    open_in_file_manager(&dir)
}

#[tauri::command]
fn open_protection_file(state: State<'_, Arc<SharedRuntime>>) -> Result<(), String> {
    let prot = ensure_protection_files(&state.portable_root);
    open_file_default_editor(Path::new(&prot.local_file_path))
}

#[tauri::command]
fn open_external_url(app: AppHandle, url: String) -> Result<(), String> {
    app.opener()
        .open_url(url, None::<&str>)
        .map_err(|e| format!("Nie można otworzyć linku: {}", e))
}

#[tauri::command]
async fn uninstall_server(
    app: AppHandle,
    state: State<'_, Arc<SharedRuntime>>,
    server_id: String,
) -> Result<(), String> {
    let prof = profile_by_id(&server_id).ok_or_else(|| "Nieznany serwer".to_string())?;
    let running = state
        .running_counts
        .lock()
        .map(|c| if server_id == "ultra" { c.ultra } else { c.long })
        .unwrap_or(0);
    if running > 0 {
        return Err(format!(
            "Zamknij wszystkie otwarte okna {} przed odinstalowaniem.",
            prof.title
        ));
    }
    if state.is_busy.load(Ordering::SeqCst) {
        return Err("Inna operacja jest w toku.".to_string());
    }

    let dir = state.folder_for(&server_id);
    if dir.starts_with(&state.portable_root) && dir != state.portable_root && dir.exists() {
        fs::remove_dir_all(&dir)
            .map_err(|e| format!("Nie można usunąć folderu {}: {}", dir.display(), e))?;
    }

    let state_file = state.portable_root.join(prof.state_file_name);
    if state_file.exists() {
        let _ = fs::remove_file(&state_file);
    }

    let mut meta = load_meta(&state.portable_root);
    meta.last_updated.remove(&server_id);
    save_meta(&state.portable_root, &meta);

    let mut st = state
        .states
        .lock()
        .ok()
        .and_then(|m| m.get(&server_id).cloned())
        .unwrap_or_else(|| ServerRuntimeState::initial(prof));
    st.local_version = "brak".to_string();
    st.last_updated_text = "—".to_string();
    st.has_client_files = false;
    st.has_executable = false;
    if let Ok(mm) = state.remote_manifests.lock() {
        if let Some(m) = mm.get(&server_id) {
            st.delta_files_count = m.files.len();
            st.delta_download_bytes = m.files.iter().map(|f| f.c).sum();
        }
    }
    st.recompute_needs_update();
    state.emit_server_state(&app, &server_id, st);
    state.push_log_internal(
        Some(&app),
        format!("Odinstalowano {} (usunięto {}).", prof.title, dir.display()),
    );

    Ok(())
}

#[tauri::command]
fn full_uninstall(app: AppHandle, state: State<'_, Arc<SharedRuntime>>) -> Result<(), String> {
    let counts = state
        .running_counts
        .lock()
        .map(|c| c.clone())
        .unwrap_or_default();
    if counts.long + counts.ultra > 0 {
        return Err("Zamknij wszystkie otwarte okna gry przed pełnym odinstalowaniem.".to_string());
    }

    execute_full_uninstall_windows(&state.portable_root)?;
    app.exit(0);
    Ok(())
}

#[tauri::command]
fn save_settings(
    app: AppHandle,
    state: State<'_, Arc<SharedRuntime>>,
    settings: LauncherSettings,
) -> Result<(), String> {
    save_settings_disk(&state.portable_root, &settings)?;
    if let Ok(mut guard) = state.settings.lock() {
        *guard = settings.clone();
    }
    state.sync_all_window_title_mods(Some(&app));
    state.push_log_internal(
        Some(&app),
        format!(
            "Zapisano ustawienia (def={}, anim={}, title={}, reactivate={}, autoClose={}, relaunch={})",
            settings.default_server_id,
            if settings.enable_animations { "ON" } else { "OFF" },
            if settings.custom_window_title { "ON" } else { "OFF" },
            if settings.reactivate_on_clients_closed { "ON" } else { "OFF" },
            if settings.auto_close_on_play { "ON" } else { "OFF" },
            if settings.relaunch_on_clients_closed { "ON" } else { "OFF" },
        ),
    );
    Ok(())
}

#[tauri::command]
fn save_local_protection_rules(
    app: AppHandle,
    state: State<'_, Arc<SharedRuntime>>,
    rules: ProtectionRuleSet,
) -> Result<ProtectionState, String> {
    let updated = save_local_rules(&state.portable_root, &rules)?;
    if let Ok(mut guard) = state.protection.lock() {
        *guard = updated.clone();
    }
    state.push_log_internal(
        Some(&app),
        format!(
            "Zapisano protection_rules.local.json (nie usuwaj: {}, nie zmieniaj: {}).",
            updated.local.do_not_delete.len(),
            updated.local.do_not_modify.len()
        ),
    );
    Ok(updated)
}

#[tauri::command]
fn set_log_drawer_open(app: AppHandle, open: bool) -> Result<(), String> {
    if let Some(win) = app.get_webview_window("main") {
        let height = if open { 708.0 } else { 552.0 };
        win.set_size(Size::Logical(LogicalSize {
            width: 880.0,
            height,
        }))
        .map_err(|e| format!("Błąd zmiany rozmiaru okna: {}", e))?;
    }
    Ok(())
}

fn start_running_client_monitor(app: AppHandle, rt: Arc<SharedRuntime>) {
    std::thread::spawn(move || {
        let mut prev_total = 0usize;
        let mut last_counts = RunningCounts::default();

        loop {
            std::thread::sleep(Duration::from_millis(1500));

            let mut folder_map = HashMap::new();
            let mut exe_map = HashMap::new();
            if let Ok(states) = rt.states.lock() {
                for (id, st) in states.iter() {
                    folder_map.insert(id.clone(), st.folder_name.clone());
                    exe_map.insert(id.clone(), st.executable_name.clone());
                }
            }

            let counts = count_running_clients(&rt.portable_root, &folder_map, &exe_map);
            let total = counts.long + counts.ultra;

            if counts != last_counts {
                last_counts = counts.clone();
                if let Ok(mut guard) = rt.running_counts.lock() {
                    *guard = counts.clone();
                }
                let _ = app.emit("launcher:running", counts);
            }

            if prev_total > 0 && total == 0 {
                let settings = rt
                    .settings
                    .lock()
                    .map(|s| s.clone())
                    .unwrap_or_default();
                if settings.reactivate_on_clients_closed && !settings.auto_close_on_play {
                    if let Some(win) = app.get_webview_window("main") {
                        let _ = win.unminimize();
                        let _ = win.show();
                        let _ = win.set_focus();
                    }
                }
            }

            prev_total = total;
        }
    });
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let runtime = Arc::new(SharedRuntime::new());
    let monitor_rt = runtime.clone();

    tauri::Builder::default()
        .plugin(tauri_plugin_opener::init())
        .manage(runtime)
        .setup(move |app| {
            start_running_client_monitor(app.handle().clone(), monitor_rt);
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            get_initial_state,
            refresh_all,
            start_update,
            repair_executable,
            cancel_update,
            launch_client,
            open_server_folder,
            open_protection_file,
            open_external_url,
            uninstall_server,
            full_uninstall,
            save_settings,
            save_local_protection_rules,
            set_log_drawer_open,
        ])
        .run(tauri::generate_context!())
        .expect("error while running XXXOTS Launcher for Windows");
}

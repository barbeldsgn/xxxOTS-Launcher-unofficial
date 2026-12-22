mod models;
mod online;
mod protection;
mod self_update;
mod updater;
mod windows_ops;

use chrono::Local;
use models::{
    CompletedEvent, FileManifestJson, InitialLauncherPayload, LauncherMetaJson,
    LauncherSelfUpdateProgressPayload, LauncherSettings, LauncherUpdateInfo, LogLine,
    OtClientConfigJson, PROFILES, PendingUpdateCelebration, ProtectionRuleSet, ProtectionState,
    RunningCounts, ServerRuntimeState, ServerStateEvent, StartupCheckResult, UpdateProgressPayload,
    VersionStateJson, profile_by_id,
};
use protection::{ProtectionMatcher, ensure_protection_files, save_local_rules};
use reqwest::Client;
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tauri::{AppHandle, Emitter, Manager, State};
use tauri_plugin_opener::OpenerExt;
use updater::{
    build_http_client, compute_needed_entries, fetch_gzip_manifest, fetch_launcher_config,
    run_delta_update, run_full_zip_fallback, sanitize_folder_name,
};
use windows_ops::{
    count_running_clients, ensure_barbel_mods_scaffold, execute_full_uninstall_windows,
    is_dir_writable, open_file_default_editor, open_in_file_manager, resolve_portable_root,
    spawn_relaunch_watcher_windows, spawn_windows_client,
};

const SETTINGS_FILENAME: &str = "launcher_settings.json";
const META_FILENAME: &str = "launcher_meta.json";
const MAX_LOGS: usize = 250;

struct SharedRuntime {
    portable_root: PathBuf,
    http: Client,
    launched_from_game_exit: bool,
    startup_celebration: Mutex<Option<PendingUpdateCelebration>>,
    settings: Mutex<LauncherSettings>,
    states: Mutex<HashMap<String, ServerRuntimeState>>,
    remote_configs: Mutex<HashMap<String, OtClientConfigJson>>,
    remote_manifests: Mutex<HashMap<String, FileManifestJson>>,
    protection: Mutex<ProtectionState>,
    running_counts: Mutex<RunningCounts>,
    known_pid_clean_mode: Mutex<HashMap<u32, bool>>,
    logs: Mutex<Vec<LogLine>>,
    next_log_id: AtomicU64,
    is_busy: AtomicBool,
    cancel_flag: Arc<AtomicBool>,
    self_update_cancel: Arc<AtomicBool>,
    available_launcher_update: Mutex<Option<LauncherUpdateInfo>>,
    is_applying_launcher_update: AtomicBool,
}

impl SharedRuntime {
    fn new() -> Self {
        let portable_root = resolve_portable_root();
        let http = build_http_client().expect("Failed to create HTTP client");
        let launched_from_game_exit = std::env::args().any(|a| a == "--from-game-exit");
        let settings = load_settings(&portable_root);
        let protection = ensure_protection_files(&portable_root);

        let current_ver = env!("CARGO_PKG_VERSION");
        let mut meta = load_meta(&portable_root);
        let mut meta_changed = false;
        let mut validated_celebration: Option<PendingUpdateCelebration> = None;
        let mut mismatch_log: Option<String> = None;

        if let Some(pending) = meta.pending_update_celebration.take() {
            meta_changed = true;
            if self_update::compare_semver(&pending.to_version, current_ver) == std::cmp::Ordering::Equal {
                validated_celebration = Some(pending);
            } else {
                mismatch_log = Some(format!(
                    "OSTRZEŻENIE [SelfUpdate]: Niezgodność wersji po aktualizacji (oczekiwano v{}, uruchomiono v{}) — pomijam ekran sukcesu.",
                    pending.to_version, current_ver
                ));
            }
        }

        if !launched_from_game_exit && meta.skipped_launcher_version.is_some() {
            meta.skipped_launcher_version = None;
            meta_changed = true;
        }

        if meta_changed {
            save_meta(&portable_root, &meta);
        }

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
            launched_from_game_exit,
            startup_celebration: Mutex::new(validated_celebration.clone()),
            settings: Mutex::new(settings),
            states: Mutex::new(states),
            remote_configs: Mutex::new(HashMap::new()),
            remote_manifests: Mutex::new(HashMap::new()),
            protection: Mutex::new(protection),
            running_counts: Mutex::new(RunningCounts::default()),
            known_pid_clean_mode: Mutex::new(HashMap::new()),
            logs: Mutex::new(Vec::new()),
            next_log_id: AtomicU64::new(1),
            is_busy: AtomicBool::new(false),
            cancel_flag: Arc::new(AtomicBool::new(false)),
            self_update_cancel: Arc::new(AtomicBool::new(false)),
            available_launcher_update: Mutex::new(None),
            is_applying_launcher_update: AtomicBool::new(false),
        };

        rt.push_log_internal(
            None,
            format!(
                "XXXOTS Native Windows Launcher v{} (TRYB PORTABLE • {})",
                current_ver,
                rt.portable_root.display()
            ),
        );
        if let Some(ref celeb) = validated_celebration {
            rt.push_log_internal(
                None,
                format!(
                    "SUKCES [SelfUpdate]: Zaktualizowano launcher do v{} (z v{}).",
                    celeb.to_version, celeb.from_version
                ),
            );
        }
        if let Some(msg) = mismatch_log {
            rt.push_log_internal(None, msg);
        }
        if is_onedrive_path(&rt.portable_root) {
            rt.push_log_internal(
                None,
                "UWAGA: Folder gry znajduje się w OneDrive! Synchronizacja w tle może blokować pliki minimapy (.otmm) i powodować crashe (np. po wejściu w TP). Przenieś folder launchera np. do C:\\Games\\XXXOTS.".to_string(),
            );
        }
        rt.ensure_all_barbel_mods_scaffolds(None);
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

    fn apply_online_counts(&self, app: &AppHandle, long_count: Option<u32>, ultra_count: Option<u32>) {
        let updates = [("long", long_count), ("ultra", ultra_count)];
        for (server_id, count) in updates {
            let next_state = {
                let Ok(mut map) = self.states.lock() else {
                    continue;
                };
                if let Some(st) = map.get_mut(server_id) {
                    st.online_players = count;
                    Some(st.clone())
                } else {
                    None
                }
            };
            if let Some(state) = next_state {
                let _ = app.emit(
                    "launcher:state",
                    ServerStateEvent {
                        server_id: server_id.to_string(),
                        state,
                    },
                );
            }
        }
    }

    fn current_matcher(&self) -> Arc<ProtectionMatcher> {
        let prot = ensure_protection_files(&self.portable_root);
        if let Ok(mut guard) = self.protection.lock() {
            *guard = prot.clone();
        }
        Arc::new(ProtectionMatcher::compile(&prot.local))
    }

    fn ensure_barbel_mods_scaffold_for(&self, app: Option<&AppHandle>, server_id: &str) {
        let Some(prof) = profile_by_id(server_id) else {
            return;
        };
        let dir = self.folder_for(server_id);
        match ensure_barbel_mods_scaffold(&dir) {
            Ok(created) if !created.is_empty() => {
                self.push_log_internal(
                    app,
                    format!(
                        "[BarbelMods] Utworzono bazową strukturę ({}): {}",
                        prof.title,
                        created.join(", ")
                    ),
                );
            }
            Ok(_) => {}
            Err(err) => {
                self.push_log_internal(
                    app,
                    format!("OSTRZEŻENIE [BarbelMods] ({}): {}", prof.title, err),
                );
            }
        }
    }

    fn ensure_all_barbel_mods_scaffolds(&self, app: Option<&AppHandle>) {
        for prof in &PROFILES {
            self.ensure_barbel_mods_scaffold_for(app, prof.id);
        }
    }

    fn refresh_running_counts_now(&self, app: &AppHandle) -> RunningCounts {
        let mut folder_map = HashMap::new();
        let mut exe_map = HashMap::new();
        if let Ok(states) = self.states.lock() {
            for (id, st) in states.iter() {
                folder_map.insert(id.clone(), st.folder_name.clone());
                exe_map.insert(id.clone(), st.executable_name.clone());
            }
        }

        let counts = if let Ok(mut pid_map) = self.known_pid_clean_mode.lock() {
            count_running_clients(&self.portable_root, &folder_map, &exe_map, &mut pid_map)
        } else {
            let mut tmp = HashMap::new();
            count_running_clients(&self.portable_root, &folder_map, &exe_map, &mut tmp)
        };

        let mut changed = false;
        if let Ok(mut guard) = self.running_counts.lock() {
            if *guard != counts {
                *guard = counts.clone();
                changed = true;
            }
        }
        if changed {
            let _ = app.emit("launcher:running", counts.clone());
        }
        counts
    }
}

fn is_onedrive_path(path: &Path) -> bool {
    let lower = path.to_string_lossy().to_ascii_lowercase();
    lower.contains("\\onedrive") || lower.contains("/onedrive")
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
    let pending_celebration = state
        .startup_celebration
        .lock()
        .ok()
        .and_then(|mut g| g.take());
    let meta = load_meta(&state.portable_root);
    let skipped_launcher_version = meta.skipped_launcher_version;
    let pending_layout_transition = meta.pending_layout_transition;

    InitialLauncherPayload {
        launcher_version: env!("CARGO_PKG_VERSION").to_string(),
        portable_root: state.portable_root.to_string_lossy().to_string(),
        is_writable: is_dir_writable(&state.portable_root),
        launched_from_game_exit: state.launched_from_game_exit,
        pending_celebration,
        skipped_launcher_version,
        pending_layout_transition,
        settings,
        states,
        running_counts,
        protection,
        logs,
    }
}

#[tauri::command]
fn clear_pending_layout_transition(state: State<'_, Arc<SharedRuntime>>) {
    let mut meta = load_meta(&state.portable_root);
    if meta.pending_layout_transition.is_some() {
        meta.pending_layout_transition = None;
        save_meta(&state.portable_root, &meta);
    }
}

#[tauri::command]
async fn startup_check_launcher_update(
    app: AppHandle,
    state: State<'_, Arc<SharedRuntime>>,
) -> Result<StartupCheckResult, String> {
    let auto_check = state
        .settings
        .lock()
        .map(|s| s.auto_check_launcher_updates)
        .unwrap_or(true);

    if !auto_check {
        if let Ok(mut guard) = state.available_launcher_update.lock() {
            *guard = None;
        }
        let online = self_update::check_connectivity_only(&state.http).await;
        return Ok(StartupCheckResult {
            status: if online { "ready" } else { "offline" }.to_string(),
            update: None,
            show_fullscreen: false,
        });
    }

    let current_version = env!("CARGO_PKG_VERSION");
    match self_update::check_for_launcher_update_status(
        &state.http,
        current_version,
        &state.portable_root,
    )
    .await
    {
        Ok(self_update::ManifestCheckOutcome::Offline) => Ok(StartupCheckResult {
            status: "offline".to_string(),
            update: None,
            show_fullscreen: false,
        }),
        Ok(self_update::ManifestCheckOutcome::UpToDate) => {
            if let Ok(mut guard) = state.available_launcher_update.lock() {
                *guard = None;
            }
            Ok(StartupCheckResult {
                status: "ready".to_string(),
                update: None,
                show_fullscreen: false,
            })
        }
        Ok(self_update::ManifestCheckOutcome::UpdateAvailable(info)) => {
            if let Ok(mut guard) = state.available_launcher_update.lock() {
                *guard = Some(info.clone());
            }
            let mode = if info.will_use_delta {
                "delta .zstpatch"
            } else {
                "pełny .exe"
            };
            state.push_log_internal(
                Some(&app),
                format!(
                    "[SelfUpdate] Dostępna aktualizacja launchera v{} (lokalna: v{}, tryb: {}).",
                    info.version, info.current_version, mode
                ),
            );
            if !info.can_write {
                state.push_log_internal(
                    Some(&app),
                    format!(
                        "UWAGA [SelfUpdate]: Brak praw zapisu w katalogu launchera ({}). Pobierz nową wersję ręcznie ze strony Release.",
                        state.portable_root.display()
                    ),
                );
            }
            let skipped = load_meta(&state.portable_root).skipped_launcher_version;
            let skip_fullscreen = state.launched_from_game_exit
                && skipped.as_deref() == Some(info.version.as_str());
            Ok(StartupCheckResult {
                status: "update_available".to_string(),
                update: Some(info),
                show_fullscreen: !skip_fullscreen,
            })
        }
        Err(err) => {
            state.push_log_internal(
                Some(&app),
                format!(
                    "OSTRZEŻENIE [SelfUpdate]: Nie udało się sprawdzić aktualizacji launchera: {}",
                    err
                ),
            );
            let online = self_update::check_connectivity_only(&state.http).await;
            Ok(StartupCheckResult {
                status: if online { "ready" } else { "offline" }.to_string(),
                update: None,
                show_fullscreen: false,
            })
        }
    }
}

#[tauri::command]
async fn check_launcher_update(
    app: AppHandle,
    state: State<'_, Arc<SharedRuntime>>,
) -> Result<Option<LauncherUpdateInfo>, String> {
    let auto_check = state
        .settings
        .lock()
        .map(|s| s.auto_check_launcher_updates)
        .unwrap_or(true);

    if !auto_check {
        if let Ok(mut guard) = state.available_launcher_update.lock() {
            *guard = None;
        }
        return Ok(None);
    }

    let current_version = env!("CARGO_PKG_VERSION");
    match self_update::check_for_launcher_update_status(
        &state.http,
        current_version,
        &state.portable_root,
    )
    .await
    {
        Ok(self_update::ManifestCheckOutcome::UpdateAvailable(info)) => {
            if let Ok(mut guard) = state.available_launcher_update.lock() {
                *guard = Some(info.clone());
            }
            Ok(Some(info))
        }
        Ok(self_update::ManifestCheckOutcome::UpToDate) => {
            if let Ok(mut guard) = state.available_launcher_update.lock() {
                *guard = None;
            }
            Ok(None)
        }
        Ok(self_update::ManifestCheckOutcome::Offline) => Ok(None),
        Err(err) => {
            state.push_log_internal(
                Some(&app),
                format!(
                    "OSTRZEŻENIE [SelfUpdate]: Nie udało się sprawdzić aktualizacji launchera: {}",
                    err
                ),
            );
            Ok(None)
        }
    }
}

#[tauri::command]
fn skip_launcher_update(state: State<'_, Arc<SharedRuntime>>, version: String) {
    let trimmed = version.trim().to_string();
    let mut meta = load_meta(&state.portable_root);
    meta.skipped_launcher_version = if trimmed.is_empty() { None } else { Some(trimmed) };
    save_meta(&state.portable_root, &meta);
}

#[tauri::command]
fn cancel_launcher_update(state: State<'_, Arc<SharedRuntime>>) {
    state.self_update_cancel.store(true, Ordering::SeqCst);
}

#[tauri::command]
async fn apply_launcher_update(
    app: AppHandle,
    state: State<'_, Arc<SharedRuntime>>,
) -> Result<(), String> {
    let rt = state.inner().clone();

    if !is_dir_writable(&rt.portable_root) {
        let msg = format!(
            "Brak praw zapisu w katalogu launchera ({}). Uruchom launcher w zapisywalnym folderze lub pobierz nową wersję ręcznie z GitHub.",
            rt.portable_root.display()
        );
        rt.push_log_internal(Some(&app), format!("BŁĄD [SelfUpdate]: {}", msg));
        return Err(msg);
    }

    if rt
        .is_applying_launcher_update
        .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
        .is_err()
    {
        return Err("Aktualizacja launchera jest już w toku.".to_string());
    }

    if rt
        .is_busy
        .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
        .is_err()
    {
        rt.is_applying_launcher_update.store(false, Ordering::SeqCst);
        let msg = "Trwa pobieranie lub aktualizacja gry — poczekaj na jej zakończenie przed aktualizacją launchera.".to_string();
        rt.push_log_internal(Some(&app), format!("UWAGA [SelfUpdate]: {}", msg));
        return Err(msg);
    }

    let info_opt = rt
        .available_launcher_update
        .lock()
        .ok()
        .and_then(|g| g.clone());

    let Some(info) = info_opt else {
        rt.is_busy.store(false, Ordering::SeqCst);
        rt.is_applying_launcher_update.store(false, Ordering::SeqCst);
        return Err("Brak dostępnej aktualizacji launchera.".to_string());
    };

    rt.self_update_cancel.store(false, Ordering::SeqCst);
    rt.push_log_internal(
        Some(&app),
        format!(
            "[SelfUpdate] Rozpoczynam aktualizację launchera do v{}...",
            info.version
        ),
    );

    tokio::spawn(async move {
        let emit_self_prog = |applying: bool,
                              value: f64,
                              done: u64,
                              total: u64,
                              speed: f64,
                              stage: &str,
                              label: String,
                              err: Option<String>| {
            let _ = app.emit(
                "launcher:self-update-progress",
                LauncherSelfUpdateProgressPayload {
                    is_applying: applying,
                    progress_value: value,
                    downloaded_bytes: done,
                    total_bytes: total,
                    speed_m_bps: speed,
                    stage: stage.to_string(),
                    label,
                    error_text: err,
                },
            );
        };

        emit_self_prog(
            true,
            0.03,
            0,
            info.download_bytes,
            0.0,
            "downloading",
            "Pobieranie zmian...".to_string(),
            None,
        );

        let app_prog = app.clone();
        let app_log = app.clone();
        let rt_log = rt.clone();

        let stage_res = self_update::download_and_stage_windows_update(
            &rt.http,
            &info,
            rt.self_update_cancel.clone(),
            move |val, done, total, speed, label, stage| {
                let _ = app_prog.emit(
                    "launcher:self-update-progress",
                    LauncherSelfUpdateProgressPayload {
                        is_applying: true,
                        progress_value: val,
                        downloaded_bytes: done,
                        total_bytes: total,
                        speed_m_bps: speed,
                        stage,
                        label,
                        error_text: None,
                    },
                );
            },
            move |msg| {
                rt_log.push_log_internal(Some(&app_log), msg);
            },
        )
        .await;

        match stage_res {
            Ok((current_exe, new_exe, used_delta)) => {
                rt.push_log_internal(
                    Some(&app),
                    format!(
                        "SUKCES [SelfUpdate]: Zweryfikowano v{} ({}). Restart i podmiana pliku launchera...",
                        info.version,
                        if used_delta { "delta .zstpatch" } else { "pełny .exe" }
                    ),
                );
                let mut meta = load_meta(&rt.portable_root);
                meta.pending_update_celebration = Some(PendingUpdateCelebration {
                    from_version: info.current_version.clone(),
                    to_version: info.version.clone(),
                });
                meta.skipped_launcher_version = None;
                save_meta(&rt.portable_root, &meta);

                match self_update::spawn_windows_self_replace_and_relaunch(&current_exe, &new_exe) {
                    Ok(()) => {
                        tokio::time::sleep(Duration::from_millis(220)).await;
                        app.exit(0);
                    }
                    Err(err) => {
                        let _ = fs::remove_file(&new_exe);
                        let mut rollback_meta = load_meta(&rt.portable_root);
                        rollback_meta.pending_update_celebration = None;
                        save_meta(&rt.portable_root, &rollback_meta);
                        rt.push_log_internal(
                            Some(&app),
                            format!("BŁĄD [SelfUpdate]: {}", err),
                        );
                        emit_self_prog(false, 0.0, 0, 0, 0.0, "error", String::new(), Some(err));
                        rt.is_busy.store(false, Ordering::SeqCst);
                        rt.is_applying_launcher_update.store(false, Ordering::SeqCst);
                    }
                }
            }
            Err(err) if err == "CANCELLED" => {
                let mut meta = load_meta(&rt.portable_root);
                meta.skipped_launcher_version = Some(info.version.clone());
                save_meta(&rt.portable_root, &meta);
                rt.push_log_internal(
                    Some(&app),
                    format!("[SelfUpdate] Anulowano aktualizację launchera v{}.", info.version),
                );
                emit_self_prog(false, 0.0, 0, 0, 0.0, "cancelled", String::new(), None);
                rt.is_busy.store(false, Ordering::SeqCst);
                rt.is_applying_launcher_update.store(false, Ordering::SeqCst);
            }
            Err(err) if err == "ALREADY_UP_TO_DATE" => {
                if let Ok(mut guard) = rt.available_launcher_update.lock() {
                    *guard = None;
                }
                rt.push_log_internal(
                    Some(&app),
                    "[SelfUpdate] Plik launchera jest już zgodny z docelową sumą SHA-256.".to_string(),
                );
                emit_self_prog(false, 0.0, 0, 0, 0.0, "done", String::new(), None);
                rt.is_busy.store(false, Ordering::SeqCst);
                rt.is_applying_launcher_update.store(false, Ordering::SeqCst);
            }
            Err(err) => {
                rt.push_log_internal(
                    Some(&app),
                    format!("BŁĄD [SelfUpdate]: {}", err),
                );
                emit_self_prog(false, 0.0, 0, 0, 0.0, "error", String::new(), Some(err));
                rt.is_busy.store(false, Ordering::SeqCst);
                rt.is_applying_launcher_update.store(false, Ordering::SeqCst);
            }
        }
    });

    Ok(())
}

#[tauri::command]
async fn refresh_all(app: AppHandle, state: State<'_, Arc<SharedRuntime>>) -> Result<(), String> {
    let rt = state.inner().clone();

    // Fetch live online player counts asynchronously in parallel without blocking manifest refresh
    {
        let app_online = app.clone();
        let rt_online = rt.clone();
        tokio::spawn(async move {
            let (long_cnt, ultra_cnt) = online::fetch_all_online_counts(&rt_online.http).await;
            rt_online.apply_online_counts(&app_online, long_cnt, ultra_cnt);
        });
    }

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
                    if let Ok(map) = rt_c.states.lock() {
                        if let Some(latest) = map.get(prof_copy.id) {
                            st.online_players = latest.online_players;
                        }
                    }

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
                    if let Ok(map) = rt_c.states.lock() {
                        if let Some(latest) = map.get(prof_copy.id) {
                            st.online_players = latest.online_players;
                        }
                    }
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
                rt.ensure_barbel_mods_scaffold_for(Some(&app), &sid);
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
    clean_mode: Option<bool>,
) -> Result<(), String> {
    let prof = profile_by_id(&server_id).ok_or_else(|| "Nieznany serwer".to_string())?;
    let folder = state.folder_for(&server_id);
    let exe_name = state.executable_for(&server_id);
    let is_clean = clean_mode.unwrap_or(false);
    let mode_label = if is_clean { "clean / PPM" } else { "normal / LPM" };

    state.ensure_barbel_mods_scaffold_for(Some(&app), &server_id);
    let pid = spawn_windows_client(&folder, &exe_name, is_clean)?;
    if let Ok(mut pid_map) = state.known_pid_clean_mode.lock() {
        pid_map.insert(pid, is_clean);
    }
    state.refresh_running_counts_now(&app);
    state.push_log_internal(
        Some(&app),
        format!(
            "Uruchomiono {} ({}) [tryb: {}, PID: {}].",
            prof.title, exe_name, mode_label, pid
        ),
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
    let (prev_single_mode, prev_default_server) = state
        .settings
        .lock()
        .map(|g| (g.single_server_mode, g.default_server_id.clone()))
        .unwrap_or((false, "long".to_string()));

    save_settings_disk(&state.portable_root, &settings)?;
    if let Ok(mut guard) = state.settings.lock() {
        *guard = settings.clone();
    }
    if prev_single_mode != settings.single_server_mode {
        let mut meta = load_meta(&state.portable_root);
        meta.pending_layout_transition = Some(
            if settings.single_server_mode {
                "toSingle"
            } else {
                "toDual"
            }
            .to_string(),
        );
        save_meta(&state.portable_root, &meta);
    } else if settings.single_server_mode && prev_default_server != settings.default_server_id {
        let mut meta = load_meta(&state.portable_root);
        meta.pending_layout_transition = Some(
            if settings.default_server_id == "ultra" {
                "switchToUltra"
            } else {
                "switchToLong"
            }
            .to_string(),
        );
        save_meta(&state.portable_root, &meta);
    }
    if !settings.auto_check_launcher_updates {
        if let Ok(mut guard) = state.available_launcher_update.lock() {
            *guard = None;
        }
    }
    state.push_log_internal(
        Some(&app),
        format!(
            "Zapisano ustawienia (def={}, single={}, anim={}, reactivate={}, autoClose={}, relaunch={}, autoUpd={})",
            settings.default_server_id,
            if settings.single_server_mode { "ON" } else { "OFF" },
            if settings.enable_animations { "ON" } else { "OFF" },
            if settings.reactivate_on_clients_closed { "ON" } else { "OFF" },
            if settings.auto_close_on_play { "ON" } else { "OFF" },
            if settings.relaunch_on_clients_closed { "ON" } else { "OFF" },
            if settings.auto_check_launcher_updates { "ON" } else { "OFF" },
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
async fn pick_protection_path(
    state: State<'_, Arc<SharedRuntime>>,
    server_id: String,
    pick_folder: bool,
) -> Result<Option<String>, String> {
    let preferred_dir = state.folder_for(&server_id);
    let portable_root = state.portable_root.clone();
    let start_dir = if preferred_dir.exists() {
        preferred_dir.clone()
    } else {
        portable_root.clone()
    };

    // Collect server root folders (longest/most specific first) + portable_root for clean relative stripping
    let mut candidate_roots: Vec<PathBuf> = vec![preferred_dir];
    for prof in PROFILES {
        let dyn_dir = state.folder_for(prof.id);
        if !candidate_roots.contains(&dyn_dir) {
            candidate_roots.push(dyn_dir);
        }
        let def_dir = portable_root.join(prof.default_folder_name);
        if !candidate_roots.contains(&def_dir) {
            candidate_roots.push(def_dir);
        }
    }
    candidate_roots.push(portable_root.clone());

    let picked = tokio::task::spawn_blocking(move || {
        let mut dialog = rfd::FileDialog::new().set_directory(&start_dir);
        if pick_folder {
            dialog = dialog.set_title("Wybierz folder z katalogu klienta do ochrony");
            dialog.pick_folder()
        } else {
            dialog = dialog.set_title("Wybierz plik z katalogu klienta do ochrony");
            dialog.pick_file()
        }
    })
    .await
    .map_err(|e| format!("Błąd okna wyboru: {}", e))?;

    let Some(selected) = picked else {
        return Ok(None);
    };

    let selected_norm = fs::canonicalize(&selected).unwrap_or(selected.clone());
    let mut rel_opt: Option<String> = None;

    for root in &candidate_roots {
        let root_norm = fs::canonicalize(root).unwrap_or_else(|_| root.clone());
        if selected_norm == root_norm {
            return Err("Wskazano główny folder launchera lub klienta — wybierz konkretny plik albo podfolder wewnątrz.".to_string());
        }
        if let Ok(rel) = selected_norm.strip_prefix(&root_norm) {
            let s = rel.to_string_lossy().replace('\\', "/");
            let trimmed = s.trim_start_matches('/').trim_end_matches('/').to_string();
            if !trimmed.is_empty() {
                rel_opt = Some(trimmed);
                break;
            }
        }
    }

    let base_pattern = match rel_opt {
        Some(rel) => rel,
        None => selected
            .file_name()
            .map(|n| n.to_string_lossy().to_string())
            .unwrap_or_default(),
    };

    if base_pattern.is_empty() {
        return Ok(None);
    }

    let final_pattern = if pick_folder || selected.is_dir() {
        format!("{}/**", base_pattern)
    } else {
        base_pattern
    };

    Ok(Some(final_pattern))
}

#[tauri::command]
fn clear_logs(state: State<'_, Arc<SharedRuntime>>) {
    if let Ok(mut logs) = state.logs.lock() {
        logs.clear();
    }
}

fn start_running_client_monitor(app: AppHandle, rt: Arc<SharedRuntime>) {
    std::thread::spawn(move || {
        let mut prev_total = 0usize;

        loop {
            std::thread::sleep(Duration::from_millis(1500));

            let counts = rt.refresh_running_counts_now(&app);
            let total = counts.long + counts.ultra;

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
            clear_pending_layout_transition,
            startup_check_launcher_update,
            check_launcher_update,
            skip_launcher_update,
            cancel_launcher_update,
            apply_launcher_update,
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
            pick_protection_path,
            clear_logs,
        ])
        .run(tauri::generate_context!())
        .expect("error while running XXXOTS Launcher for Windows");
}

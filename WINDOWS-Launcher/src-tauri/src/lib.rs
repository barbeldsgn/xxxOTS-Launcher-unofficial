mod barbel_mods;
mod models;
mod online;
mod protection;
mod self_update;
mod updater;
mod windows_ops;

use barbel_mods::{
    BarbelModsManifestJson, cleanup_barbel_mods_for_server, compute_barbel_mods_diff,
    fetch_barbel_mods_manifest, has_barbel_mods_artifacts, has_barbel_mods_installed_files,
    load_local_barbel_state, remove_local_barbel_state, run_barbel_mods_sync,
    save_local_barbel_state,
};
use chrono::Local;
use models::{
    CompletedEvent, ConfirmRemovalsEvent, DisableBarbelModsResult, FileManifestJson, InitialLauncherPayload,
    LauncherMetaJson, LauncherSelfUpdateProgressPayload, LauncherSettings, LauncherUpdateInfo,
    LogLine, OtClientConfigJson, PROFILES, PendingUpdateCelebration, ProtectionRuleSet,
    ProtectionState, RunningCounts, ServerProfileDef, ServerRuntimeState, ServerStateEvent,
    StartupCheckResult, UpdateProgressPayload, VersionStateJson, profile_by_id,
};
use protection::{
    LOCAL_RULES_FILENAME, ProtectionMatcher, builtin_default_rules,
    ensure_barbel_mods_protection_rules,
    ensure_protection_files, has_barbel_mods_protection_rules, remove_barbel_mods_protection_rules,
    save_local_rules,
};
use reqwest::Client;
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, SystemTime};
use sysinfo::System;
use tauri::{AppHandle, Emitter, Manager, State};
use tauri_plugin_opener::OpenerExt;
use updater::{
    DeltaError, atomic_write_file_windows, build_http_client, compute_needed_entries, fetch_gzip_manifest,
    fetch_launcher_config, fetch_specific_manifest_entries_to_memory, join_safe_path,
    run_delta_update, run_full_zip_fallback, sanitize_folder_name,
};
use windows_ops::{
    acquire_instance_lock, count_running_clients, execute_full_uninstall_windows, is_dir_writable, open_in_file_manager,
    resolve_portable_root, spawn_relaunch_watcher_windows, spawn_windows_client,
};

pub const LAUNCHER_VERSION: &str = env!("CARGO_PKG_VERSION");

const SETTINGS_FILENAME: &str = "launcher_settings.json";
const META_FILENAME: &str = "launcher_meta.json";
const MAX_LOGS: usize = 250;
const XXXOTSRC_REL_PATH: &str = "mods/xxxotsrc.lua";

/// Owned RAII guard that guarantees an atomic busy flag is always released on early return,
/// completion, or panic — including inside detached `tokio::spawn` tasks.
struct OwnedBusyGuard(Arc<AtomicBool>);

impl Drop for OwnedBusyGuard {
    fn drop(&mut self) {
        self.0.store(false, Ordering::SeqCst);
    }
}

struct SharedRuntime {
    portable_root: PathBuf,
    http: Client,
    launched_from_game_exit: bool,
    startup_celebration: Mutex<Option<PendingUpdateCelebration>>,
    settings: Mutex<LauncherSettings>,
    states: Mutex<HashMap<String, ServerRuntimeState>>,
    remote_configs: Mutex<HashMap<String, OtClientConfigJson>>,
    remote_manifests: Mutex<HashMap<String, FileManifestJson>>,
    remote_barbel_manifest: Mutex<Option<BarbelModsManifestJson>>,
    protection: Mutex<ProtectionState>,
    matcher_cache: Mutex<Option<(Option<SystemTime>, Arc<ProtectionMatcher>)>>,
    process_system: Mutex<System>,
    running_counts: Mutex<RunningCounts>,
    known_pid_clean_mode: Mutex<HashMap<u32, bool>>,
    logs: Mutex<Vec<LogLine>>,
    next_log_id: AtomicU64,
    is_busy: Arc<AtomicBool>,
    /// Serwer, którego dotyczy trwająca operacja (`None` = wszystkie). Blokada tego pola
    /// rozdziela też start gry od rozpoczęcia operacji na jej plikach.
    busy_server: Mutex<Option<String>>,
    cancel_flag: Arc<AtomicBool>,
    self_update_cancel: Arc<AtomicBool>,
    available_launcher_update: Mutex<Option<LauncherUpdateInfo>>,
    is_applying_launcher_update: Arc<AtomicBool>,
}

impl SharedRuntime {
    fn new() -> Self {
        let portable_root = resolve_portable_root();
        let (http, http_init_err) = match build_http_client() {
            Ok(client) => (client, None),
            Err(err) => (Client::new(), Some(err)),
        };
        let launched_from_game_exit = std::env::args().any(|a| a == "--from-game-exit");
        let settings = load_settings(&portable_root);
        let protection = ensure_protection_files(&portable_root);
        let protection_error = protection.load_error.clone();

        let current_ver = LAUNCHER_VERSION;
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
                if self_update::compare_semver(&pending.to_version, current_ver)
                    == std::cmp::Ordering::Greater
                {
                    meta.failed_launcher_version = Some(pending.to_version);
                }
            }
        }

        if let Some(ref skipped) = meta.skipped_launcher_version {
            if self_update::compare_semver(skipped, current_ver) != std::cmp::Ordering::Greater {
                meta.skipped_launcher_version = None;
                meta_changed = true;
            }
        }

        if let Some(ref failed) = meta.failed_launcher_version {
            if self_update::compare_semver(failed, current_ver) != std::cmp::Ordering::Greater {
                meta.failed_launcher_version = None;
                meta_changed = true;
            }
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
            st.barbel_mods_has_files =
                has_barbel_mods_installed_files(&dir, &portable_root, prof.id);
            if let Some(bm_state) = load_local_barbel_state(&portable_root, prof.id) {
                st.barbel_mods_installed_version = Some(bm_state.version);
                st.barbel_mods_last_updated_text = bm_state
                    .updated_at
                    .filter(|s| !s.trim().is_empty())
                    .unwrap_or_else(|| "—".to_string());
                st.barbel_mods_wiki_date = bm_state.wiki_generated;
            }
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
            remote_barbel_manifest: Mutex::new(None),
            protection: Mutex::new(protection),
            matcher_cache: Mutex::new(None),
            process_system: Mutex::new(System::new()),
            running_counts: Mutex::new(RunningCounts::default()),
            known_pid_clean_mode: Mutex::new(HashMap::new()),
            logs: Mutex::new(Vec::new()),
            next_log_id: AtomicU64::new(1),
            is_busy: Arc::new(AtomicBool::new(false)),
            busy_server: Mutex::new(None),
            cancel_flag: Arc::new(AtomicBool::new(false)),
            self_update_cancel: Arc::new(AtomicBool::new(false)),
            available_launcher_update: Mutex::new(None),
            is_applying_launcher_update: Arc::new(AtomicBool::new(false)),
        };

        rt.push_log_internal(
            None,
            format!(
                "XXXOTS Native Windows Launcher v{} (TRYB PORTABLE • {})",
                current_ver,
                rt.portable_root.display()
            ),
        );
        if let Some(err) = http_init_err {
            rt.push_log_internal(
                None,
                format!("OSTRZEŻENIE: {} (użyto domyślnego klienta HTTP).", err),
            );
        }
        if let Some(err) = protection_error {
            rt.push_log_internal(None, format!("BŁĄD [Ochrona plików]: {}", err));
        }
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
        rt
    }

    /// Zajmuje launcher na czas operacji na plikach; zwraca `None`, gdy trwa już inna.
    fn try_begin_operation(&self, server_id: Option<&str>) -> Option<OwnedBusyGuard> {
        let mut scope = self.busy_server.lock().ok()?;
        self.is_busy
            .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
            .ok()?;
        *scope = server_id.map(str::to_string);
        Some(OwnedBusyGuard(self.is_busy.clone()))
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

    /// Wczytuje reguły ochrony z dysku i odświeża ich kopię w pamięci.
    fn reload_protection(&self) -> ProtectionState {
        let prot = ensure_protection_files(&self.portable_root);
        self.set_protection(prot.clone());
        prot
    }

    fn set_protection(&self, prot: ProtectionState) {
        if let Ok(mut guard) = self.protection.lock() {
            *guard = prot;
        }
        if let Ok(mut cache) = self.matcher_cache.lock() {
            *cache = None;
        }
    }

    fn current_matcher(&self) -> Result<Arc<ProtectionMatcher>, String> {
        let local_path = self.portable_root.join(LOCAL_RULES_FILENAME);
        let mtime = fs::metadata(&local_path).ok().and_then(|m| m.modified().ok());
        if let Ok(cache) = self.matcher_cache.lock() {
            if let Some((cached_mtime, ref cached_matcher)) = *cache {
                if cached_mtime == mtime && mtime.is_some() {
                    return Ok(cached_matcher.clone());
                }
            }
        }
        let prot = self.reload_protection();
        if let Some(err) = prot.load_error {
            return Err(err);
        }
        let compiled = Arc::new(ProtectionMatcher::compile(&prot.local)?);
        let final_mtime = fs::metadata(&local_path).ok().and_then(|m| m.modified().ok());
        if let Ok(mut cache) = self.matcher_cache.lock() {
            *cache = Some((final_mtime, compiled.clone()));
        }
        Ok(compiled)
    }

    /// Zaznacza lub zdejmuje potrzebę przywrócenia `mods/xxxotsrc.lua` przez „Napraw .exe”.
    fn set_pending_baseline_restore(&self, server_id: &str, pending: bool) {
        let mut meta = load_meta(&self.portable_root);
        let listed = meta.pending_baseline_restore.iter().any(|s| s == server_id);
        if listed == pending {
            return;
        }
        if pending {
            meta.pending_baseline_restore.push(server_id.to_string());
        } else {
            meta.pending_baseline_restore.retain(|s| s != server_id);
        }
        save_meta(&self.portable_root, &meta);
    }

    /// Dopisuje do informacji o aktualizacji, czy jej instalacja już raz się nie powiodła.
    fn mark_failed_install(&self, mut info: LauncherUpdateInfo) -> LauncherUpdateInfo {
        info.install_failed_before = load_meta(&self.portable_root)
            .failed_launcher_version
            .is_some_and(|v| {
                self_update::compare_semver(&v, &info.version) == std::cmp::Ordering::Equal
            });
        info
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

        let counts = if let (Ok(mut sys), Ok(mut pid_map)) =
            (self.process_system.lock(), self.known_pid_clean_mode.lock())
        {
            count_running_clients(
                &mut sys,
                &self.portable_root,
                &folder_map,
                &exe_map,
                &mut pid_map,
            )
        } else {
            let mut tmp_sys = System::new();
            let mut tmp = HashMap::new();
            count_running_clients(
                &mut tmp_sys,
                &self.portable_root,
                &folder_map,
                &exe_map,
                &mut tmp,
            )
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
        .and_then(|s| LauncherSettings::from_json_str(&s))
        .unwrap_or_default()
}

fn save_settings_disk(root: &Path, settings: &LauncherSettings) -> Result<(), String> {
    let path = root.join(SETTINGS_FILENAME);
    let json = serde_json::to_string_pretty(settings)
        .map_err(|e| format!("Błąd serializacji ustawień: {}", e))?;
    atomic_write_file_windows(&path, json.as_bytes())
        .map_err(|e| format!("Błąd zapisu launcher_settings.json: {}", e))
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
        let _ = atomic_write_file_windows(&path, json.as_bytes());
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
        let _ = atomic_write_file_windows(&root.join(state_file), json.as_bytes());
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
        launcher_version: LAUNCHER_VERSION.to_string(),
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

    let current_version = LAUNCHER_VERSION;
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
            let info = state.mark_failed_install(info);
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

    let current_version = LAUNCHER_VERSION;
    match self_update::check_for_launcher_update_status(
        &state.http,
        current_version,
        &state.portable_root,
    )
    .await
    {
        Ok(self_update::ManifestCheckOutcome::UpdateAvailable(info)) => {
            let info = state.mark_failed_install(info);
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
    let applying_guard = OwnedBusyGuard(rt.is_applying_launcher_update.clone());

    let Some(busy_guard) = rt.try_begin_operation(None) else {
        let msg = "Trwa pobieranie lub aktualizacja gry — poczekaj na jej zakończenie przed aktualizacją launchera.".to_string();
        rt.push_log_internal(Some(&app), format!("UWAGA [SelfUpdate]: {}", msg));
        return Err(msg);
    };

    let info_opt = rt
        .available_launcher_update
        .lock()
        .ok()
        .and_then(|g| g.clone());

    let Some(info) = info_opt else {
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
        let (_applying_guard, _busy_guard) = (applying_guard, busy_guard);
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
                for seconds_left in (1..=3).rev() {
                    emit_self_prog(
                        true,
                        1.0,
                        info.download_bytes,
                        info.download_bytes,
                        0.0,
                        "completed",
                        format!("Restart launchera za {}...", seconds_left),
                        None,
                    );
                    tokio::time::sleep(Duration::from_secs(1)).await;
                }

                let mut meta = load_meta(&rt.portable_root);
                meta.pending_update_celebration = Some(PendingUpdateCelebration {
                    from_version: info.current_version.clone(),
                    to_version: info.version.clone(),
                });
                meta.skipped_launcher_version = None;
                save_meta(&rt.portable_root, &meta);

                // Bez tego zapisu po nieudanej podmianie nie wykrylibyśmy błędu i launcher
                // mógłby restartować się w kółko.
                if load_meta(&rt.portable_root).pending_update_celebration
                    != meta.pending_update_celebration
                {
                    let _ = fs::remove_file(&new_exe);
                    let err = "Nie można zapisać pliku launcher_meta.json — aktualizacja launchera przerwana.".to_string();
                    rt.push_log_internal(Some(&app), format!("BŁĄD [SelfUpdate]: {}", err));
                    emit_self_prog(false, 0.0, 0, 0, 0.0, "error", String::new(), Some(err));
                    return;
                }

                match self_update::spawn_windows_self_replace_and_relaunch(&current_exe, &new_exe) {
                    Ok(()) => {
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
            }
            Err(err) => {
                rt.push_log_internal(
                    Some(&app),
                    format!("BŁĄD [SelfUpdate]: {}", err),
                );
                emit_self_prog(false, 0.0, 0, 0, 0.0, "error", String::new(), Some(err));
            }
        }
    });

    Ok(())
}

#[tauri::command]
async fn refresh_all(app: AppHandle, state: State<'_, Arc<SharedRuntime>>) -> Result<(), String> {
    let rt = state.inner().clone();
    let settings_snapshot = rt
        .settings
        .lock()
        .map(|s| s.clone())
        .unwrap_or_default();
    let any_barbel_enabled = settings_snapshot.any_barbel_mods_enabled();
    let any_barbel_installed = PROFILES.iter().any(|p| {
        let dir = rt.folder_for(p.id);
        has_barbel_mods_installed_files(&dir, &rt.portable_root, p.id)
    });
    let should_fetch_barbel_manifest = any_barbel_enabled || any_barbel_installed;

    // Fetch live online player counts asynchronously in parallel without blocking manifest refresh
    {
        let app_online = app.clone();
        let rt_online = rt.clone();
        tokio::spawn(async move {
            let (long_cnt, ultra_cnt) = online::fetch_all_online_counts(&rt_online.http).await;
            rt_online.apply_online_counts(&app_online, long_cnt, ultra_cnt);
        });
    }

    // Fetch shared BarbelMods manifest asynchronously in parallel with server config refreshes
    // (also fetched passively when disabled-but-installed so UI can show skipped status accurately)
    let (bm_tx, bm_rx) =
        tokio::sync::watch::channel::<Option<(Option<BarbelModsManifestJson>, Option<String>)>>(
            if should_fetch_barbel_manifest {
                None
            } else {
                Some((None, None))
            },
        );
    if should_fetch_barbel_manifest {
        let app_bm = app.clone();
        let rt_bm = rt.clone();
        tokio::spawn(async move {
            let outcome = match fetch_barbel_mods_manifest(&rt_bm.http).await {
                Ok(m) => {
                    if let Ok(mut guard) = rt_bm.remote_barbel_manifest.lock() {
                        *guard = Some(m.clone());
                    }
                    (Some(m), None)
                }
                Err(err) => {
                    if any_barbel_enabled {
                        rt_bm.push_log_internal(
                            Some(&app_bm),
                            format!("OSTRZEŻENIE [BarbelMods]: {}", err),
                        );
                    }
                    let cached = rt_bm
                        .remote_barbel_manifest
                        .lock()
                        .ok()
                        .and_then(|g| g.clone());
                    (cached, Some(err))
                }
            };
            let _ = bm_tx.send(Some(outcome));
        });
    }

    for prof in &PROFILES {
        let app_c = app.clone();
        let rt_c = rt.clone();
        let prof_copy = *prof;
        let mut bm_rx_c = bm_rx.clone();
        let bm_enabled_for_server = settings_snapshot.barbel_mods_enabled_for(prof_copy.id);

        tokio::spawn(async move {
            let mut st = rt_c
                .states
                .lock()
                .ok()
                .and_then(|m| m.get(prof_copy.id).cloned())
                .unwrap_or_else(|| ServerRuntimeState::initial(&prof_copy));
            st.is_checking = true;
            st.error_text = None;
            st.barbel_mods_error = None;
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

                    let mut official_delta_count = 0usize;
                    let mut official_delta_bytes = 0u64;

                    if let Some(ref files_url) = otc.files_url {
                        match fetch_gzip_manifest(
                            &rt_c.http,
                            files_url,
                            otc.files_sha256.as_deref(),
                        )
                        .await
                        {
                            Ok(manifest) => {
                                // Przy błędnym pliku reguł liczymy zmiany według reguł domyślnych;
                                // sama aktualizacja jest wtedy zablokowana.
                                let matcher = match rt_c.current_matcher() {
                                    Ok(m) => Some(m),
                                    Err(err) => {
                                        rt_c.push_log_internal(
                                            Some(&app_c),
                                            format!("BŁĄD [Ochrona plików]: {}", err),
                                        );
                                        ProtectionMatcher::compile(&builtin_default_rules())
                                            .ok()
                                            .map(Arc::new)
                                    }
                                };
                                if !has_files || !has_exe {
                                    official_delta_count = manifest.files.len();
                                    official_delta_bytes = manifest.files.iter().map(|f| f.c).sum();
                                } else if let Some(mat_c) = matcher {
                                    let dest_c = dest_root.clone();
                                    let man_c = manifest.clone();
                                    let cancel_dummy = AtomicBool::new(false);
                                    if let Ok((needed, _)) = tokio::task::spawn_blocking(move || {
                                        compute_needed_entries(&man_c, &dest_c, &mat_c, &cancel_dummy)
                                    })
                                    .await
                                    {
                                        official_delta_count = needed.len();
                                        official_delta_bytes = needed.iter().map(|f| f.c).sum();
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

                    // Await parallel BarbelMods manifest fetch result (already resolved immediately when disabled)
                    let (bm_manifest, bm_fetch_err) = if bm_rx_c.wait_for(|v| v.is_some()).await.is_ok() {
                        bm_rx_c.borrow().clone().unwrap_or((None, None))
                    } else {
                        (None, None)
                    };

                    // Independent BarbelMods SHA-256 diff — runs per server when enabled, even when Naroxx client is up to date!
                    let local_bm = load_local_barbel_state(&rt_c.portable_root, prof_copy.id);
                    let has_bm_files = has_barbel_mods_installed_files(
                        &dest_root,
                        &rt_c.portable_root,
                        prof_copy.id,
                    );
                    let bm_last_updated = local_bm
                        .as_ref()
                        .and_then(|s| s.updated_at.clone())
                        .filter(|s| !s.trim().is_empty())
                        .unwrap_or_else(|| "—".to_string());
                    let mut bm_delta_count = 0usize;
                    let mut bm_delta_bytes = 0u64;
                    let mut bm_stale_count = 0usize;
                    let mut bm_remote_version: Option<String> = bm_manifest
                        .as_ref()
                        .map(|m| m.version.clone());
                    let mut bm_wiki_date: Option<String> = bm_manifest
                        .as_ref()
                        .and_then(|m| m.wiki_generated.clone())
                        .or_else(|| local_bm.as_ref().and_then(|s| s.wiki_generated.clone()));

                    if bm_enabled_for_server && has_files && has_exe {
                        if let Some(ref bm) = bm_manifest {
                            bm_remote_version = Some(bm.version.clone());
                            if bm.wiki_generated.is_some() {
                                bm_wiki_date = bm.wiki_generated.clone();
                            }
                            let dest_c = dest_root.clone();
                            let bm_c = bm.clone();
                            let local_bm_c = local_bm.clone();
                            let cancel_dummy = AtomicBool::new(false);
                            if let Ok(diff) = tokio::task::spawn_blocking(move || {
                                compute_barbel_mods_diff(
                                    &bm_c,
                                    &dest_c,
                                    local_bm_c.as_ref(),
                                    &cancel_dummy,
                                )
                            })
                            .await
                            {
                                bm_delta_count = diff.needed.len();
                                bm_delta_bytes = diff.download_bytes;
                                bm_stale_count = diff.stale_paths.len();
                            }
                        }
                    }

                    if let Ok(mut rc) = rt_c.remote_configs.lock() {
                        rc.insert(prof_copy.id.to_string(), otc.clone());
                    }

                    let total_delta_files = official_delta_count + bm_delta_count;
                    let total_delta_bytes = official_delta_bytes.saturating_add(bm_delta_bytes);

                    st.local_version = local_ver;
                    st.last_updated_text = updated_at;
                    st.remote_version = Some(otc.version.clone());
                    st.remote_size_mb = otc.size_mb;
                    st.folder_name = folder_name;
                    st.executable_name = exe_name;
                    st.has_client_files = has_files;
                    st.has_executable = has_exe;
                    st.official_delta_files_count = official_delta_count;
                    st.official_delta_download_bytes = official_delta_bytes;
                    st.barbel_mods_installed_version = local_bm.map(|s| s.version);
                    st.barbel_mods_last_updated_text = bm_last_updated;
                    st.barbel_mods_has_files = has_bm_files;
                    st.barbel_mods_remote_version = bm_remote_version.clone();
                    st.barbel_mods_wiki_date = bm_wiki_date;
                    st.barbel_mods_delta_files_count = bm_delta_count;
                    st.barbel_mods_delta_download_bytes = bm_delta_bytes;
                    st.barbel_mods_stale_count = bm_stale_count;
                    st.barbel_mods_error = if bm_enabled_for_server && has_files && has_exe {
                        bm_fetch_err
                    } else {
                        None
                    };
                    st.delta_files_count = total_delta_files;
                    st.delta_download_bytes = total_delta_bytes;
                    st.is_checking = false;
                    st.error_text = None;
                    st.recompute_needs_update();
                    if let Ok(map) = rt_c.states.lock() {
                        if let Some(latest) = map.get(prof_copy.id) {
                            st.online_players = latest.online_players;
                        }
                    }

                    rt_c.emit_server_state(&app_c, prof_copy.id, st);
                    if total_delta_files > 0 || bm_stale_count > 0 {
                        let bm_note = if bm_delta_count > 0 || bm_stale_count > 0 {
                            format!(
                                " [BarbelMods v{}: +{} / -{} plików]",
                                bm_remote_version.as_deref().unwrap_or("?"),
                                bm_delta_count,
                                bm_stale_count
                            )
                        } else {
                            String::new()
                        };
                        rt_c.push_log_internal(
                            Some(&app_c),
                            format!(
                                "{}: v{} • do pobrania {} plików ({:.2} MB){}",
                                prof_copy.title,
                                otc.version,
                                total_delta_files,
                                total_delta_bytes as f64 / 1_048_576.0,
                                bm_note
                            ),
                        );
                    } else {
                        rt_c.push_log_internal(
                            Some(&app_c),
                            format!(
                                "{}: aktualny (v{}, całość ~{} MB{})",
                                prof_copy.title,
                                otc.version,
                                otc.size_mb.unwrap_or(0),
                                if bm_enabled_for_server {
                                    format!(
                                        ", BarbelMods v{}",
                                        bm_remote_version.as_deref().unwrap_or("OK")
                                    )
                                } else {
                                    String::new()
                                }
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

async fn run_update_internal(
    app: AppHandle,
    rt: Arc<SharedRuntime>,
    server_id: String,
    force_official_check: bool,
    confirmed_removals: usize,
) -> Result<(), String> {
    let prof = profile_by_id(&server_id).ok_or_else(|| "Nieznany serwer".to_string())?;

    let Some(busy_guard) = rt.try_begin_operation(Some(&server_id)) else {
        rt.push_log_internal(Some(&app), "Inna operacja w toku — spróbuj za chwilę.".to_string());
        return Ok(());
    };

    // Bez poprawnych reguł ochrony nie wiadomo, których plików nie wolno ruszać.
    if let Err(err) = rt.current_matcher() {
        rt.push_log_internal(Some(&app), format!("BŁĄD [Ochrona plików]: {}", err));
        return Err(err);
    }

    // Refuse ANY update (official client OR BarbelMods-only) while this server's client is running,
    // using a fresh process scan instead of potentially stale 1.5s cached counts.
    let counts = rt.refresh_running_counts_now(&app);
    let running_now = if server_id == "ultra" {
        counts.ultra
    } else {
        counts.long
    };
    if running_now > 0 {
        let msg = if force_official_check {
            format!(
                "Nie można naprawić {} — najpierw zamknij wszystkie otwarte okna gry.",
                prof.title
            )
        } else {
            format!(
                "OTClient ({}) jest uruchomiony. Zamknij wszystkie okna gry i spróbuj ponownie.",
                prof.title
            )
        };
        rt.push_log_internal(Some(&app), msg);
        return Ok(());
    }

    if force_official_check {
        rt.push_log_internal(
            Some(&app),
            format!(
                "Napraw .exe: weryfikacja SHA-256 i naprawa plików dla {}...",
                prof.title
            ),
        );
    }

    rt.cancel_flag.store(false, Ordering::SeqCst);
    let sid = server_id.clone();

    tokio::spawn(async move {
        let _busy_guard = busy_guard;
        let session_max_prog = Arc::new(std::sync::Mutex::new(0.0_f64));
        let emit_prog = {
            let app_e = app.clone();
            let sid_e = sid.clone();
            let max_e = session_max_prog.clone();
            move |busy: bool, val: f64, done: u64, total: u64, speed: f64, label: String| {
                let effective_val = if busy {
                    if let Ok(mut g) = max_e.lock() {
                        let clamped = val.clamp(0.0, 1.0).max(*g);
                        *g = clamped;
                        clamped
                    } else {
                        val.clamp(0.0, 1.0)
                    }
                } else {
                    if let Ok(mut g) = max_e.lock() {
                        *g = 0.0;
                    }
                    0.0
                };
                let _ = app_e.emit(
                    "launcher:progress",
                    UpdateProgressPayload {
                        server_id: sid_e.clone(),
                        is_busy: busy,
                        progress_value: effective_val,
                        downloaded_bytes: done,
                        total_bytes: total,
                        speed_m_bps: speed,
                        label,
                    },
                );
            }
        };

        let enable_barbel_mods = rt
            .settings
            .lock()
            .map(|s| s.barbel_mods_enabled_for(&sid))
            .unwrap_or_else(|_| sid != "ultra");

        // When BarbelMods is enabled, ensure protection rules shield mods/xxxotsrc.lua & mods/barbel_mods/**
        if enable_barbel_mods {
            match ensure_barbel_mods_protection_rules(&rt.portable_root) {
                Ok(updated_prot) => rt.set_protection(updated_prot),
                Err(e) => {
                    rt.push_log_internal(Some(&app), format!("BŁĄD [Ochrona plików]: {}", e));
                    emit_prog(false, 0.0, 0, 0, 0.0, String::new());
                    return;
                }
            }
        }

        emit_prog(true, 0.0, 0, 0, 0.0, "Sprawdzanie zmian...".to_string());

        // Zawsze świeże dane: launcher mógł stać otwarty wiele godzin, a w tym czasie serwer
        // mógł wydać nową wersję.
        let otc = match fetch_launcher_config(&rt.http, prof.launcher_json_url).await {
            Ok(c) => c,
            Err(e) => {
                rt.push_log_internal(Some(&app), format!("BŁĄD ({}): {}", prof.title, e));
                emit_prog(false, 0.0, 0, 0, 0.0, String::new());
                return;
            }
        };
        let previous_otc = rt
            .remote_configs
            .lock()
            .ok()
            .and_then(|mut rc| rc.insert(sid.clone(), otc.clone()));
        let server_files_changed = previous_otc
            .map(|prev| prev.sha256 != otc.sha256 || prev.files_sha256 != otc.files_sha256)
            .unwrap_or(true);
        if let Ok(mut map) = rt.states.lock() {
            if let Some(st) = map.get_mut(&sid) {
                st.remote_version = Some(otc.version.clone());
                st.remote_size_mb = otc.size_mb;
                st.folder_name =
                    sanitize_folder_name(otc.folder.as_deref(), prof.default_folder_name);
                st.executable_name =
                    sanitize_folder_name(otc.executable.as_deref(), prof.default_executable);
            }
        }

        let dest_root = rt.folder_for(&sid);
        let exe_name = rt.executable_for(&sid);
        let has_files = dest_root.join("init.lua").is_file();
        let has_exe = dest_root.join(&exe_name).is_file();
        let (local_ver, _) = load_local_version(&rt.portable_root, &sid, prof.state_file_name);

        let (cur_official_delta, est_official_bytes, est_bm_bytes) = rt
            .states
            .lock()
            .ok()
            .and_then(|m| {
                m.get(&sid).map(|s| {
                    (
                        s.official_delta_files_count,
                        s.official_delta_download_bytes,
                        s.barbel_mods_delta_download_bytes,
                    )
                })
            })
            .unwrap_or((0, 0, 0));

        // Po nieudanym przywróceniu przy wyłączaniu BarbelMods „Napraw .exe” zdejmuje ochronę
        // z jednego pliku, który został po modach.
        let restore_baseline = force_official_check
            && !enable_barbel_mods
            && load_meta(&rt.portable_root)
                .pending_baseline_restore
                .iter()
                .any(|s| s == &sid);

        let run_official = force_official_check
            || !has_files
            || !has_exe
            || local_ver != otc.version
            || server_files_changed
            || cur_official_delta > 0;

        let cached_bm_total_bytes = rt
            .remote_barbel_manifest
            .lock()
            .ok()
            .and_then(|g| {
                g.as_ref()
                    .map(|m| m.total_size.unwrap_or_else(|| m.files.iter().map(|f| f.size).sum()))
            })
            .unwrap_or(0);

        let official_weight = if run_official && enable_barbel_mods {
            let off_b = if est_official_bytes > 0 {
                est_official_bytes as f64
            } else {
                (otc.size_mb.unwrap_or(280) as f64) * 1_048_576.0
            };
            let bm_b = if est_bm_bytes > 0 {
                est_bm_bytes as f64
            } else if cached_bm_total_bytes > 0 {
                cached_bm_total_bytes as f64
            } else {
                1_500_000.0
            };
            (off_b / (off_b + bm_b)).clamp(0.25, 0.95)
        } else {
            1.0
        };

        let mut official_written = 0usize;
        let mut official_removed = 0usize;
        let mut official_skipped = 0usize;
        let mut official_downloaded = 0u64;

        if run_official {
            emit_prog(
                true,
                0.02,
                0,
                0,
                0.0,
                "Analiza różnic plików gry (.files.gz)...".to_string(),
            );

            let manifest_opt = match otc.files_url.as_deref() {
                Some(furl) => {
                    match fetch_gzip_manifest(&rt.http, furl, otc.files_sha256.as_deref()).await {
                        Ok(m) => {
                            if let Ok(mut mm) = rt.remote_manifests.lock() {
                                mm.insert(sid.clone(), m.clone());
                            }
                            Some(m)
                        }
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
                    }
                }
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
            };

            let mut matcher = match rt.current_matcher() {
                Ok(m) => m,
                Err(e) => {
                    rt.push_log_internal(Some(&app), format!("BŁĄD [Ochrona plików]: {}", e));
                    emit_prog(false, 0.0, 0, 0, 0.0, String::new());
                    return;
                }
            };
            if restore_baseline {
                matcher = Arc::new(matcher.without_protection_for(XXXOTSRC_REL_PATH));
            }
            let prog_start = 0.02_f64;
            let prog_span = (official_weight - prog_start).max(0.05);

            let official_res = if let Some(manifest) = manifest_opt {
                let emit_delta = emit_prog.clone();
                let app_log = app.clone();
                let rt_log = rt.clone();

                let delta_res = run_delta_update(
                    &rt.http,
                    &otc,
                    &manifest,
                    &dest_root,
                    matcher.clone(),
                    rt.cancel_flag.clone(),
                    confirmed_removals,
                    move |frac, done, total, speed, label| {
                        emit_delta(
                            true,
                            (prog_start + frac * prog_span).clamp(0.0, official_weight),
                            done,
                            total,
                            speed,
                            label,
                        );
                    },
                    move |msg| {
                        rt_log.push_log_internal(Some(&app_log), msg);
                    },
                )
                .await;

                match delta_res {
                    Ok(stats) => {
                        // Tylko ta ścieżka usuwa zbędne pliki; paczka ZIP jedynie je dopisuje.
                        if restore_baseline {
                            rt.set_pending_baseline_restore(&sid, false);
                        }
                        Ok(stats)
                    }
                    Err(DeltaError::NeedsRemovalConfirmation { count, sample }) => {
                        rt.push_log_internal(
                            Some(&app),
                            format!(
                                "UWAGA ({}): serwer nie ma na liście {} plików z folderu gry (np. {}). Czekam na decyzję — nic nie usunięto.",
                                prof.title,
                                count,
                                sample.join(", ")
                            ),
                        );
                        let _ = app.emit(
                            "launcher:confirm-removals",
                            ConfirmRemovalsEvent {
                                server_id: sid.clone(),
                                repair: force_official_check,
                                count,
                                sample,
                            },
                        );
                        emit_prog(false, 0.0, 0, 0, 0.0, String::new());
                        return;
                    }
                    Err(DeltaError::Failed(e))
                        if e == "CANCELLED" || e.contains("Nie można podmienić pliku") =>
                    {
                        Err(e)
                    }
                    Err(DeltaError::Failed(e)) => {
                        rt.push_log_internal(
                            Some(&app),
                            format!(
                                "Delta nie powiodła się ({}): {} — przełączam na pełną paczkę ZIP...",
                                prof.title, e
                            ),
                        );
                        let emit_fb = emit_prog.clone();
                        run_full_zip_fallback(
                            &rt.http,
                            &otc,
                            &dest_root,
                            matcher,
                            rt.cancel_flag.clone(),
                            move |frac, done, total, speed, label| {
                                emit_fb(
                                    true,
                                    (prog_start + frac * prog_span).clamp(0.0, official_weight),
                                    done,
                                    total,
                                    speed,
                                    label,
                                );
                            },
                        )
                        .await
                    }
                }
            } else {
                let emit_fb = emit_prog.clone();
                run_full_zip_fallback(
                    &rt.http,
                    &otc,
                    &dest_root,
                    matcher,
                    rt.cancel_flag.clone(),
                    move |frac, done, total, speed, label| {
                        emit_fb(
                            true,
                            (prog_start + frac * prog_span).clamp(0.0, official_weight),
                            done,
                            total,
                            speed,
                            label,
                        );
                    },
                )
                .await
            };

            match official_res {
                Ok(stats) => {
                    official_written = stats.written_files;
                    official_removed = stats.removed_files;
                    official_skipped = stats.skipped_protected;
                    official_downloaded = stats.downloaded_bytes;

                    // Persist Phase 1 official client version immediately so a subsequent Phase 2
                    // (BarbelMods) error or cancellation never loses the completed official update.
                    let phase1_updated_at = save_local_version(
                        &rt.portable_root,
                        &sid,
                        prof.state_file_name,
                        &otc.version,
                    );
                    let mut st_p1 = rt
                        .states
                        .lock()
                        .ok()
                        .and_then(|m| m.get(&sid).cloned())
                        .unwrap_or_else(|| ServerRuntimeState::initial(prof));
                    st_p1.local_version = otc.version.clone();
                    st_p1.last_updated_text = phase1_updated_at;
                    st_p1.has_client_files = dest_root.join("init.lua").is_file();
                    st_p1.has_executable = dest_root.join(&exe_name).is_file();
                    st_p1.official_delta_files_count = 0;
                    st_p1.official_delta_download_bytes = 0;
                    st_p1.delta_files_count = st_p1.barbel_mods_delta_files_count;
                    st_p1.delta_download_bytes = st_p1.barbel_mods_delta_download_bytes;
                    st_p1.error_text = None;
                    st_p1.recompute_needs_update();
                    rt.emit_server_state(&app, &sid, st_p1);
                }
                Err(e) if e == "CANCELLED" => {
                    rt.push_log_internal(
                        Some(&app),
                        format!("Aktualizacja {} została anulowana.", prof.title),
                    );
                    emit_prog(false, 0.0, 0, 0, 0.0, String::new());
                    return;
                }
                Err(e) => {
                    rt.push_log_internal(
                        Some(&app),
                        format!("BŁĄD aktualizacji {}: {}", prof.title, e),
                    );
                    emit_prog(false, 0.0, 0, 0, 0.0, String::new());
                    return;
                }
            }
        }

        // Phase 2: BarbelMods overlay sync (runs whenever enabled, even if official delta was 0)
        let mut bm_written = 0usize;
        let mut bm_removed = 0usize;
        let mut bm_downloaded = 0u64;
        let initial_bm_state = load_local_barbel_state(&rt.portable_root, &sid);
        let mut bm_version_after: Option<String> = initial_bm_state.as_ref().map(|s| s.version.clone());
        let mut bm_updated_at_after: String = initial_bm_state
            .as_ref()
            .and_then(|s| s.updated_at.clone())
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| "—".to_string());
        let mut bm_wiki_after: Option<String> = initial_bm_state
            .as_ref()
            .and_then(|s| s.wiki_generated.clone());

        if enable_barbel_mods {
            let bm_start = if run_official { official_weight } else { 0.0 };
            let bm_span = 1.0 - bm_start;
            let carry_bytes = if run_official { official_downloaded } else { 0 };

            emit_prog(
                true,
                bm_start,
                carry_bytes,
                carry_bytes,
                0.0,
                "Sprawdzanie BarbelMods (SHA-256)...".to_string(),
            );

            let bm_manifest_res = match fetch_barbel_mods_manifest(&rt.http).await {
                Ok(m) => {
                    if let Ok(mut guard) = rt.remote_barbel_manifest.lock() {
                        *guard = Some(m.clone());
                    }
                    Ok(m)
                }
                Err(err) => match rt.remote_barbel_manifest.lock().ok().and_then(|g| g.clone()) {
                    Some(cached) => Ok(cached),
                    None => Err(err),
                },
            };

            match bm_manifest_res {
                Ok(bm_manifest) => {
                    let emit_bm = emit_prog.clone();
                    match run_barbel_mods_sync(
                        &rt.http,
                        &bm_manifest,
                        &dest_root,
                        &rt.portable_root,
                        &sid,
                        initial_bm_state.as_ref(),
                        rt.cancel_flag.clone(),
                        move |frac, done, total, speed, label| {
                            let disp_done = carry_bytes.saturating_add(done);
                            let disp_total = carry_bytes.saturating_add(total);
                            emit_bm(
                                true,
                                (bm_start + frac * bm_span).clamp(0.0, 1.0),
                                disp_done,
                                disp_total,
                                speed,
                                label,
                            );
                        },
                    )
                    .await
                    {
                        Ok((bm_stats, next_bm_state)) => {
                            if let Err(e) = save_local_barbel_state(&rt.portable_root, &sid, &next_bm_state) {
                                rt.push_log_internal(
                                    Some(&app),
                                    format!("OSTRZEŻENIE [BarbelMods]: {}", e),
                                );
                            }
                            bm_written = bm_stats.written_files;
                            bm_removed = bm_stats.removed_files;
                            bm_downloaded = bm_stats.downloaded_bytes;
                            bm_version_after = Some(next_bm_state.version.clone());
                            bm_updated_at_after = next_bm_state
                                .updated_at
                                .clone()
                                .filter(|s| !s.trim().is_empty())
                                .unwrap_or_else(|| "—".to_string());
                            bm_wiki_after = next_bm_state.wiki_generated.clone();
                            rt.set_pending_baseline_restore(&sid, false);
                            if !bm_stats.kept_user_files.is_empty() {
                                rt.push_log_internal(
                                    Some(&app),
                                    format!(
                                        "[BarbelMods] Zachowano Twoje zmienione pliki (bez nadpisywania): {}.",
                                        bm_stats.kept_user_files.join(", ")
                                    ),
                                );
                            }
                            if let Some(ref dir) = bm_stats.backup_dir {
                                rt.push_log_internal(
                                    Some(&app),
                                    format!(
                                        "[BarbelMods] Przed nadpisaniem zrobiono kopię plików różniących się od zainstalowanej wersji ({}): {}",
                                        bm_stats.backed_up_files.len(),
                                        dir.display()
                                    ),
                                );
                            }
                            rt.push_log_internal(
                                Some(&app),
                                format!(
                                    "[BarbelMods] Zsynchronizowano v{} ({}): zapisano {} plików, usunięto {} ({:.2} MB).",
                                    next_bm_state.version,
                                    prof.title,
                                    bm_written,
                                    bm_removed,
                                    bm_downloaded as f64 / 1_048_576.0
                                ),
                            );
                        }
                        Err(e) if e == "CANCELLED" => {
                            rt.push_log_internal(
                                Some(&app),
                                format!("Aktualizacja BarbelMods ({}) została anulowana.", prof.title),
                            );
                            emit_prog(false, 0.0, 0, 0, 0.0, String::new());
                            return;
                        }
                        Err(e) => {
                            rt.push_log_internal(
                                Some(&app),
                                format!("BŁĄD [BarbelMods] ({}): {}", prof.title, e),
                            );
                            let mut st_err = rt
                                .states
                                .lock()
                                .ok()
                                .and_then(|m| m.get(&sid).cloned())
                                .unwrap_or_else(|| ServerRuntimeState::initial(prof));
                            st_err.barbel_mods_error = Some(e);
                            rt.emit_server_state(&app, &sid, st_err);
                            emit_prog(false, 0.0, 0, 0, 0.0, String::new());
                            return;
                        }
                    }
                }
                Err(e) => {
                    rt.push_log_internal(
                        Some(&app),
                        format!("BŁĄD [BarbelMods] ({}): {}", prof.title, e),
                    );
                    let mut st_err = rt
                        .states
                        .lock()
                        .ok()
                        .and_then(|m| m.get(&sid).cloned())
                        .unwrap_or_else(|| ServerRuntimeState::initial(prof));
                    st_err.barbel_mods_error = Some(e);
                    rt.emit_server_state(&app, &sid, st_err);
                    emit_prog(false, 0.0, 0, 0, 0.0, String::new());
                    return;
                }
            }
        }

        // Preserve official client version & last_updated_text when only BarbelMods ran
        // (Phase 1 already persisted and emitted them whenever `run_official == true`).
        let mut st = rt
            .states
            .lock()
            .ok()
            .and_then(|m| m.get(&sid).cloned())
            .unwrap_or_else(|| ServerRuntimeState::initial(prof));
        st.has_client_files = dest_root.join("init.lua").is_file();
        st.has_executable = dest_root.join(&exe_name).is_file();
        if run_official {
            st.official_delta_files_count = 0;
            st.official_delta_download_bytes = 0;
        }
        st.barbel_mods_installed_version = bm_version_after.clone();
        st.barbel_mods_last_updated_text = bm_updated_at_after;
        st.barbel_mods_has_files =
            has_barbel_mods_installed_files(&dest_root, &rt.portable_root, &sid);
        if bm_version_after.is_some() {
            st.barbel_mods_remote_version = bm_version_after;
        }
        if bm_wiki_after.is_some() {
            st.barbel_mods_wiki_date = bm_wiki_after;
        }
        st.barbel_mods_delta_files_count = 0;
        st.barbel_mods_delta_download_bytes = 0;
        st.barbel_mods_stale_count = 0;
        st.barbel_mods_error = None;
        st.delta_files_count = st.official_delta_files_count + st.barbel_mods_delta_files_count;
        st.delta_download_bytes = st
            .official_delta_download_bytes
            .saturating_add(st.barbel_mods_delta_download_bytes);
        st.error_text = None;
        st.recompute_needs_update();
        rt.emit_server_state(&app, &sid, st);

        rt.push_log_internal(
            Some(&app),
            format!(
                "SUKCES ({} v{}): zapisano {} plików, usunięto {}, chronionych pominięto {} ({:.2} MB).",
                prof.title,
                otc.version,
                official_written + bm_written,
                official_removed + bm_removed,
                official_skipped,
                (official_downloaded + bm_downloaded) as f64 / 1_048_576.0
            ),
        );
        let _ = app.emit(
            "launcher:completed",
            CompletedEvent {
                server_id: sid.clone(),
            },
        );

        emit_prog(false, 0.0, 0, 0, 0.0, String::new());
    });

    Ok(())
}

#[tauri::command]
async fn start_update(
    app: AppHandle,
    state: State<'_, Arc<SharedRuntime>>,
    server_id: String,
    confirmed_removals: Option<usize>,
) -> Result<(), String> {
    run_update_internal(
        app,
        state.inner().clone(),
        server_id,
        false,
        confirmed_removals.unwrap_or(0),
    )
    .await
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

    let pid = {
        let scope = state
            .busy_server
            .lock()
            .map_err(|_| "Nie można sprawdzić, czy trwa inna operacja.".to_string())?;
        let other_server_only = scope.as_deref().is_some_and(|s| s != server_id);
        if state.is_busy.load(Ordering::SeqCst) && !other_server_only {
            return Err(format!(
                "Trwa operacja na plikach {} — poczekaj na jej zakończenie.",
                prof.title
            ));
        }
        spawn_windows_client(&folder, &exe_name, is_clean)?
    };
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
    confirmed_removals: Option<usize>,
) -> Result<(), String> {
    run_update_internal(
        app,
        state.inner().clone(),
        server_id,
        true,
        confirmed_removals.unwrap_or(0),
    )
    .await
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
fn open_protection_file(app: AppHandle, state: State<'_, Arc<SharedRuntime>>) -> Result<(), String> {
    let prot = state.reload_protection();
    app.opener()
        .open_path(&prot.local_file_path, None::<&str>)
        .map_err(|e| format!("Nie udało się otworzyć pliku ochrony: {}", e))
}

#[tauri::command]
fn open_external_url(app: AppHandle, url: String) -> Result<(), String> {
    let trimmed = url.trim();
    if !(trimmed.starts_with("https://") || trimmed.starts_with("http://"))
        || trimmed.len() <= 8
        || trimmed.chars().any(|c| c.is_whitespace() || c.is_control())
    {
        return Err("Odrzucono nieprawidłowy lub niedozwolony adres URL.".to_string());
    }
    app.opener()
        .open_url(trimmed, None::<&str>)
        .map_err(|e| format!("Nie można otworzyć linku: {}", e))
}

fn resolve_changelog_url(source: &str) -> Result<&'static str, String> {
    match source {
        "launcher" => {
            Ok("https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Launcher-unofficial/main/CHANGELOG.md")
        }
        "barbelMods" => {
            Ok("https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/main/CHANGELOG.md")
        }
        _ => Err("Nieznane źródło listy zmian.".to_string()),
    }
}

#[tauri::command]
async fn fetch_changelog(
    state: State<'_, Arc<SharedRuntime>>,
    source: String,
) -> Result<String, String> {
    const MAX_CHANGELOG_BYTES: usize = 512 * 1024;
    let url = resolve_changelog_url(source.as_str())?;

    let mut resp = state
        .http
        .get(url)
        .timeout(Duration::from_secs(8))
        .header("Cache-Control", "no-cache")
        .send()
        .await
        .map_err(|e| format!("Nie udało się pobrać listy zmian: {}", e))?;

    if !resp.status().is_success() {
        return Err(format!("Serwer zwrócił kod HTTP {}.", resp.status().as_u16()));
    }

    if let Some(len) = resp.content_length() {
        if len > MAX_CHANGELOG_BYTES as u64 {
            return Err("Plik listy zmian przekracza dozwolony limit rozmiaru.".to_string());
        }
    }

    let mut buf: Vec<u8> = Vec::new();
    while let Some(chunk) = resp
        .chunk()
        .await
        .map_err(|e| format!("Błąd odczytu listy zmian: {}", e))?
    {
        if buf.len().saturating_add(chunk.len()) > MAX_CHANGELOG_BYTES {
            return Err("Plik listy zmian przekracza dozwolony limit rozmiaru.".to_string());
        }
        buf.extend_from_slice(&chunk);
    }

    String::from_utf8(buf)
        .map_err(|_| "Nieprawidłowe kodowanie UTF-8 pliku listy zmian.".to_string())
}

#[tauri::command]
async fn uninstall_server(
    app: AppHandle,
    state: State<'_, Arc<SharedRuntime>>,
    server_id: String,
) -> Result<(), String> {
    let prof = profile_by_id(&server_id).ok_or_else(|| "Nieznany serwer".to_string())?;
    let Some(_busy_guard) = state.try_begin_operation(Some(&server_id)) else {
        return Err("Inna operacja jest w toku.".to_string());
    };

    let counts = state.refresh_running_counts_now(&app);
    let running = if server_id == "ultra" {
        counts.ultra
    } else {
        counts.long
    };
    if running > 0 {
        return Err(format!(
            "Zamknij wszystkie otwarte okna {} przed odinstalowaniem.",
            prof.title
        ));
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
    let _ = remove_local_barbel_state(&state.portable_root, &server_id);
    state.set_pending_baseline_restore(&server_id, false);

    let mut meta = load_meta(&state.portable_root);
    meta.last_updated.remove(&server_id);
    save_meta(&state.portable_root, &meta);

    let bm_enabled_for_server = state
        .settings
        .lock()
        .map(|s| s.barbel_mods_enabled_for(&server_id))
        .unwrap_or(false);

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
    st.barbel_mods_installed_version = None;
    st.barbel_mods_last_updated_text = "—".to_string();
    st.barbel_mods_has_files = false;
    st.barbel_mods_stale_count = 0;
    st.barbel_mods_error = None;
    if bm_enabled_for_server {
        if let Ok(bm_guard) = state.remote_barbel_manifest.lock() {
            if let Some(ref bm) = *bm_guard {
                st.barbel_mods_delta_files_count = bm.files.len();
                st.barbel_mods_delta_download_bytes = bm.files.iter().map(|f| f.size).sum();
            } else {
                st.barbel_mods_delta_files_count = 0;
                st.barbel_mods_delta_download_bytes = 0;
            }
        }
    } else {
        st.barbel_mods_delta_files_count = 0;
        st.barbel_mods_delta_download_bytes = 0;
    }
    if let Ok(mm) = state.remote_manifests.lock() {
        if let Some(m) = mm.get(&server_id) {
            st.official_delta_files_count = m.files.len();
            st.official_delta_download_bytes = m.files.iter().map(|f| f.c).sum();
        }
    }
    st.delta_files_count = st.official_delta_files_count + st.barbel_mods_delta_files_count;
    st.delta_download_bytes = st
        .official_delta_download_bytes
        .saturating_add(st.barbel_mods_delta_download_bytes);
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
    let Some(_busy_guard) = state.try_begin_operation(None) else {
        return Err("Inna operacja jest w toku.".to_string());
    };

    let counts = state.refresh_running_counts_now(&app);
    if counts.long + counts.ultra > 0 {
        return Err("Zamknij wszystkie otwarte okna gry przed pełnym odinstalowaniem.".to_string());
    }

    let mut known_folders: Vec<String> = PROFILES
        .iter()
        .map(|p| p.default_folder_name.to_string())
        .collect();
    if let Ok(states) = state.states.lock() {
        for st in states.values() {
            if !known_folders.contains(&st.folder_name) {
                known_folders.push(st.folder_name.clone());
            }
        }
    }

    execute_full_uninstall_windows(&state.portable_root, &known_folders)?;
    app.exit(0);
    Ok(())
}

#[tauri::command]
fn save_settings(
    app: AppHandle,
    state: State<'_, Arc<SharedRuntime>>,
    settings: LauncherSettings,
) -> Result<(), String> {
    let (prev_single_mode, prev_default_server, prev_bm_long, prev_bm_ultra) = state
        .settings
        .lock()
        .map(|g| {
            (
                g.single_server_mode,
                g.default_server_id.clone(),
                g.enable_barbel_mods_long,
                g.enable_barbel_mods_ultra,
            )
        })
        .unwrap_or((false, "long".to_string(), true, false));

    save_settings_disk(&state.portable_root, &settings)?;
    if let Ok(mut guard) = state.settings.lock() {
        *guard = settings.clone();
    }
    let enabled_any_now =
        (!prev_bm_long && settings.enable_barbel_mods_long)
            || (!prev_bm_ultra && settings.enable_barbel_mods_ultra);
    if enabled_any_now {
        match ensure_barbel_mods_protection_rules(&state.portable_root) {
            Ok(updated_prot) => state.set_protection(updated_prot),
            Err(err) => state.push_log_internal(
                Some(&app),
                format!("BŁĄD [Ochrona plików]: {}", err),
            ),
        }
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
            "Zapisano ustawienia (def={}, single={}, anim={}, reactivate={}, autoClose={}, relaunch={}, autoUpd={}, autoInstallUpd={}, barbelLong={}, barbelUltra={})",
            settings.default_server_id,
            if settings.single_server_mode { "ON" } else { "OFF" },
            if settings.enable_animations { "ON" } else { "OFF" },
            if settings.reactivate_on_clients_closed { "ON" } else { "OFF" },
            if settings.auto_close_on_play { "ON" } else { "OFF" },
            if settings.relaunch_on_clients_closed { "ON" } else { "OFF" },
            if settings.auto_check_launcher_updates { "ON" } else { "OFF" },
            if settings.auto_install_launcher_updates { "ON" } else { "OFF" },
            if settings.enable_barbel_mods_long { "ON" } else { "OFF" },
            if settings.enable_barbel_mods_ultra { "ON" } else { "OFF" },
        ),
    );
    Ok(())
}

#[tauri::command]
fn has_barbel_mods_leftovers(
    state: State<'_, Arc<SharedRuntime>>,
    server_ids: Option<Vec<String>>,
    check_shared_rules: Option<bool>,
) -> bool {
    let targets: Vec<&str> = match server_ids {
        Some(ref list) if !list.is_empty() => PROFILES
            .iter()
            .filter(|p| list.iter().any(|s| s == p.id))
            .map(|p| p.id)
            .collect(),
        _ => PROFILES.iter().map(|p| p.id).collect(),
    };

    if check_shared_rules.unwrap_or(true) {
        let prot = ensure_protection_files(&state.portable_root);
        if has_barbel_mods_protection_rules(&prot.local) {
            return true;
        }
    }
    for sid in targets {
        let dir = state.folder_for(sid);
        if has_barbel_mods_artifacts(&dir, &state.portable_root, sid) {
            return true;
        }
    }
    false
}

#[tauri::command]
async fn disable_barbel_mods_and_cleanup(
    app: AppHandle,
    state: State<'_, Arc<SharedRuntime>>,
    server_ids: Option<Vec<String>>,
    remove_files: bool,
) -> Result<DisableBarbelModsResult, String> {
    let rt = state.inner().clone();
    let target_profiles: Vec<&'static ServerProfileDef> = match server_ids {
        Some(ref list) if !list.is_empty() => PROFILES
            .iter()
            .filter(|p| list.iter().any(|s| s == p.id))
            .collect(),
        _ => PROFILES.iter().collect(),
    };

    let _busy_guard = if remove_files {
        let Some(guard) = rt.try_begin_operation(None) else {
            return Err("Inna operacja jest w toku.".to_string());
        };
        if let Some(err) = rt.reload_protection().load_error {
            return Err(err);
        }
        let counts = rt.refresh_running_counts_now(&app);
        let target_running: usize = target_profiles
            .iter()
            .map(|p| if p.id == "ultra" { counts.ultra } else { counts.long })
            .sum();
        if target_running > 0 {
            return Err(
                "Zamknij wszystkie otwarte okna gry dla wyłączanego serwera przed usunięciem plików BarbelMods.".to_string(),
            );
        }
        Some(guard)
    } else {
        None
    };

    let mut next_settings = rt
        .settings
        .lock()
        .map(|g| g.clone())
        .unwrap_or_default();
    for prof in &target_profiles {
        if prof.id == "ultra" {
            next_settings.enable_barbel_mods_ultra = false;
        } else {
            next_settings.enable_barbel_mods_long = false;
        }
    }
    let remove_shared_rules = !next_settings.any_barbel_mods_enabled();

    let target_names = target_profiles
        .iter()
        .map(|p| p.display_name)
        .collect::<Vec<_>>()
        .join(" i ");

    let mut removed_items = Vec::new();
    let mut restored_baseline_files = 0usize;
    let mut warnings: Vec<String> = Vec::new();
    let mut notices: Vec<String> = Vec::new();

    let mut run_cleanup = |prof: &ServerProfileDef, dir: &Path, remove_rc: bool| {
        let outcome =
            cleanup_barbel_mods_for_server(dir, &rt.portable_root, prof.id, remove_rc)?;
        if remove_rc {
            rt.set_pending_baseline_restore(prof.id, false);
        }
        for item in outcome.removed {
            removed_items.push(format!("{}: {}", prof.title, item));
        }
        if let Some(backup_dir) = outcome.backup_dir {
            let msg = format!(
                "{}: zachowano kopię Twoich własnych lub zmienionych plików BarbelMods ({}) w {}",
                prof.title,
                outcome.backed_up_files,
                backup_dir.display()
            );
            rt.push_log_internal(Some(&app), format!("[BarbelMods] {}", msg));
            notices.push(msg);
        }
        Ok::<(), String>(())
    };

    let protection = if remove_files {
        for prof in &target_profiles {
            let dir = rt.folder_for(prof.id);
            let had_barbel_files =
                has_barbel_mods_installed_files(&dir, &rt.portable_root, prof.id);
            let has_official_client = dir.join("init.lua").is_file();

            if !had_barbel_files {
                // BarbelMods was never installed on this server — never touch official mods/xxxotsrc.lua.
                run_cleanup(prof, &dir, false)?;
                continue;
            }

            if !has_official_client {
                run_cleanup(prof, &dir, true)?;
                continue;
            }

            // Official client is installed: fetch and verify official baseline mods/xxxotsrc.lua
            // into memory BEFORE removing or overwriting the current file on disk.
            let mut otc_opt = rt
                .remote_configs
                .lock()
                .ok()
                .and_then(|m| m.get(prof.id).cloned());
            let mut manifest_opt = rt
                .remote_manifests
                .lock()
                .ok()
                .and_then(|m| m.get(prof.id).cloned());
            let mut fetch_err: Option<String> = None;

            if otc_opt.is_none() {
                match fetch_launcher_config(&rt.http, prof.launcher_json_url).await {
                    Ok(fetched_otc) => {
                        if let Ok(mut rc) = rt.remote_configs.lock() {
                            rc.insert(prof.id.to_string(), fetched_otc.clone());
                        }
                        otc_opt = Some(fetched_otc);
                    }
                    Err(err) => {
                        rt.push_log_internal(
                            Some(&app),
                            format!(
                                "OSTRZEŻENIE [BarbelMods] ({}): nie udało się pobrać launcher.json do przywrócenia mods/xxxotsrc.lua: {}",
                                prof.title, err
                            ),
                        );
                        fetch_err = Some(err);
                    }
                }
            }
            if manifest_opt.is_none() {
                if let Some(ref otc) = otc_opt {
                    if let Some(ref files_url) = otc.files_url {
                        match fetch_gzip_manifest(
                            &rt.http,
                            files_url,
                            otc.files_sha256.as_deref(),
                        )
                        .await
                        {
                            Ok(fetched_manifest) => {
                                if let Ok(mut mm) = rt.remote_manifests.lock() {
                                    mm.insert(prof.id.to_string(), fetched_manifest.clone());
                                }
                                manifest_opt = Some(fetched_manifest);
                            }
                            Err(err) => {
                                rt.push_log_internal(
                                    Some(&app),
                                    format!(
                                        "OSTRZEŻENIE [BarbelMods] ({}): nie udało się pobrać manifestu .files.gz do przywrócenia mods/xxxotsrc.lua: {}",
                                        prof.title, err
                                    ),
                                );
                                fetch_err = Some(err);
                            }
                        }
                    } else if fetch_err.is_none() {
                        fetch_err = Some("brak adresu manifestu .files.gz".to_string());
                    }
                }
            }

            if let (Some(otc), Some(manifest)) = (otc_opt, manifest_opt) {
                let baseline_entries: Vec<_> = manifest
                    .files
                    .iter()
                    .filter(|f| {
                        let p = f.p.replace('\\', "/").to_ascii_lowercase();
                        p == "mods/xxxotsrc.lua" || p.starts_with("mods/barbel_mods/")
                    })
                    .cloned()
                    .collect();

                if baseline_entries.is_empty() {
                    run_cleanup(prof, &dir, true)?;
                } else {
                    let cancel_dummy = Arc::new(AtomicBool::new(false));
                    match fetch_specific_manifest_entries_to_memory(
                        &rt.http,
                        &otc,
                        &baseline_entries,
                        cancel_dummy,
                    )
                    .await
                    {
                        Ok(fetched_files) => {
                            rt.set_pending_baseline_restore(prof.id, false);
                            // Remove BarbelMods directory/state while keeping mods/xxxotsrc.lua
                            // intact until the verified official bytes atomically replace it.
                            run_cleanup(prof, &dir, false)?;
                            for (rel_path, bytes) in fetched_files {
                                let target = join_safe_path(&dir, &rel_path)?;
                                atomic_write_file_windows(&target, &bytes)?;
                                restored_baseline_files += 1;
                            }
                        }
                        Err(err) => {
                            rt.set_pending_baseline_restore(prof.id, true);
                            run_cleanup(prof, &dir, false)?;
                            rt.push_log_internal(
                                Some(&app),
                                format!(
                                    "OSTRZEŻENIE [BarbelMods] ({}): nie udało się pobrać bazowego mods/xxxotsrc.lua ({}). Zachowano bieżący plik — po powrocie sieci użyj „Napraw .exe”.",
                                    prof.title, err
                                ),
                            );
                            warnings.push(format!(
                                "{}: usunięto folder BarbelMods, ale nie udało się pobrać oficjalnego mods/xxxotsrc.lua (brak sieci lub błąd serwera). Zachowano bieżący plik — po powrocie sieci użyj „Napraw .exe”.",
                                prof.title
                            ));
                        }
                    }
                }
            } else {
                rt.set_pending_baseline_restore(prof.id, true);
                run_cleanup(prof, &dir, false)?;
                let reason = fetch_err.unwrap_or_else(|| "brak połączenia".to_string());
                rt.push_log_internal(
                    Some(&app),
                    format!(
                        "OSTRZEŻENIE [BarbelMods] ({}): nie przywrócono bazowego mods/xxxotsrc.lua ({}). Zachowano bieżący plik — po powrocie sieci użyj „Napraw .exe”.",
                        prof.title, reason
                    ),
                );
                warnings.push(format!(
                    "{}: usunięto folder BarbelMods, ale nie udało się pobrać oficjalnego mods/xxxotsrc.lua ({}). Zachowano bieżący plik — po powrocie sieci użyj „Napraw .exe”.",
                    prof.title, reason
                ));
            }
        }

        let current_prot = if remove_shared_rules {
            let updated_prot = remove_barbel_mods_protection_rules(&rt.portable_root)?;
            rt.set_protection(updated_prot.clone());
            updated_prot
        } else {
            rt.protection
                .lock()
                .map(|g| g.clone())
                .unwrap_or_else(|_| ensure_protection_files(&rt.portable_root))
        };

        rt.push_log_internal(
            Some(&app),
            format!(
                "[BarbelMods] Wyłączono dla {} i usunięto pozostałości ({} elementów, przywrócono bazowych plików: {}{}).",
                target_names,
                removed_items.len(),
                restored_baseline_files,
                if remove_shared_rules {
                    ", usunięto reguły ochrony BarbelMods"
                } else {
                    ", zachowano reguły ochrony dla drugiego serwera"
                }
            ),
        );
        current_prot
    } else {
        rt.push_log_internal(
            Some(&app),
            format!(
                "[BarbelMods] Wyłączono automatyczne aktualizacje dla {} (pozostawiono istniejące pliki).",
                target_names
            ),
        );
        rt.protection
            .lock()
            .map(|g| g.clone())
            .unwrap_or_else(|_| ensure_protection_files(&rt.portable_root))
    };

    // Persist updated settings only after file cleanup & protection updates have succeeded.
    save_settings_disk(&rt.portable_root, &next_settings)?;
    if let Ok(mut guard) = rt.settings.lock() {
        *guard = next_settings;
    }

    // Update affected server states immediately so BarbelMods delta no longer blocks Play
    for prof in &target_profiles {
        let mut st = rt
            .states
            .lock()
            .ok()
            .and_then(|m| m.get(prof.id).cloned())
            .unwrap_or_else(|| ServerRuntimeState::initial(prof));
        if remove_files {
            st.barbel_mods_installed_version = None;
            st.barbel_mods_last_updated_text = "—".to_string();
            st.barbel_mods_has_files = false;
        }
        st.barbel_mods_delta_files_count = 0;
        st.barbel_mods_delta_download_bytes = 0;
        st.barbel_mods_stale_count = 0;
        st.barbel_mods_error = None;
        st.delta_files_count = st.official_delta_files_count;
        st.delta_download_bytes = st.official_delta_download_bytes;
        st.recompute_needs_update();
        rt.emit_server_state(&app, prof.id, st);
    }

    Ok(DisableBarbelModsResult {
        protection,
        removed_items,
        restored_baseline_files,
        warnings,
        notices,
    })
}

#[tauri::command]
fn get_protection_state(state: State<'_, Arc<SharedRuntime>>) -> ProtectionState {
    state.reload_protection()
}

#[tauri::command]
fn save_local_protection_rules(
    app: AppHandle,
    state: State<'_, Arc<SharedRuntime>>,
    rules: ProtectionRuleSet,
) -> Result<ProtectionState, String> {
    let updated = save_local_rules(&state.portable_root, &rules)?;
    state.set_protection(updated.clone());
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
    let Some(_instance_lock) = acquire_instance_lock(&resolve_portable_root()) else {
        // Po zamknięciu gry obserwator uruchamia launcher sam, więc wtedy nie pokazujemy okna.
        if !std::env::args().any(|a| a == "--from-game-exit") {
            rfd::MessageDialog::new()
                .set_title("XXXOTS Launcher")
                .set_description("Launcher z tego folderu jest już uruchomiony.")
                .show();
        }
        return;
    };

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
            fetch_changelog,
            uninstall_server,
            full_uninstall,
            save_settings,
            has_barbel_mods_leftovers,
            disable_barbel_mods_and_cleanup,
            get_protection_state,
            save_local_protection_rules,
            pick_protection_path,
            clear_logs,
        ])
        .run(tauri::generate_context!())
        .expect("error while running XXXOTS Launcher for Windows");
}

#[cfg(test)]
mod tests {
    use super::resolve_changelog_url;

    #[test]
    fn changelog_source_allowlist_maps_known_sources() {
        assert_eq!(
            resolve_changelog_url("launcher"),
            Ok("https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Launcher-unofficial/main/CHANGELOG.md")
        );
        assert_eq!(
            resolve_changelog_url("barbelMods"),
            Ok("https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/main/CHANGELOG.md")
        );
    }

    #[test]
    fn changelog_source_allowlist_rejects_invalid_or_arbitrary_urls() {
        assert!(resolve_changelog_url("").is_err());
        assert!(resolve_changelog_url("unknown").is_err());
        assert!(resolve_changelog_url("barbelmods").is_err());
        assert!(resolve_changelog_url(" launcher ").is_err());
        assert!(resolve_changelog_url("https://evil.example/CHANGELOG.md").is_err());
        assert!(resolve_changelog_url("https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Launcher-unofficial/main/CHANGELOG.md").is_err());
    }
}

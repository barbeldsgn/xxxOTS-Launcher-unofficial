use crate::updater::{
    atomic_write_file_windows, join_safe_path, launcher_user_agent, sanitize_relative_path,
    sha256_bytes, sha256_file,
};
use chrono::Local;
use reqwest::header::USER_AGENT;
use reqwest::Client;
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::sync::Semaphore;
use walkdir::WalkDir;

pub const BARBEL_MODS_MANIFEST_URL: &str =
    "https://github.com/barbeldsgn/xxxOTS-Client-unofficial/releases/latest/download/mods-manifest.json";
pub const BARBEL_MODS_MAX_CONCURRENT: usize = 6;
/// Folder obok launchera na kopie własnych plików. Celowo poza `mods/`, bo klient gry
/// wczytałby stamtąd zdublowane moduły.
pub const BARBEL_BACKUP_DIR: &str = "barbel_mods_backup";
const USER_OWNED_PREFIX: &str = "mods/barbel_mods/barbel_wiki/custom/";
const XXXOTSRC_REL_PATH: &str = "mods/xxxotsrc.lua";
const MANIFEST_TIMEOUT_SECS: u64 = 20;
const MAX_BARBEL_MANIFEST_BYTES: u64 = 4 * 1024 * 1024;
const MAX_BARBEL_FILE_BYTES: u64 = 32 * 1024 * 1024;
pub const ALLOWED_BARBEL_URL_PREFIXES: [&str; 2] = [
    "https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/",
    "https://github.com/barbeldsgn/xxxOTS-Client-unofficial/",
];

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BarbelModsManifestJson {
    pub version: String,
    #[serde(default)]
    pub tag: Option<String>,
    #[serde(default)]
    pub wiki_generated: Option<String>,
    #[serde(default)]
    pub file_count: Option<usize>,
    #[serde(default)]
    pub total_size: Option<u64>,
    #[serde(default)]
    pub files: Vec<BarbelModsFileEntry>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BarbelModsFileEntry {
    pub path: String,
    pub sha256: String,
    pub size: u64,
    pub url: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BarbelModsLocalState {
    pub version: String,
    #[serde(default)]
    pub tag: Option<String>,
    #[serde(default)]
    pub wiki_generated: Option<String>,
    #[serde(default)]
    pub updated_at: Option<String>,
    #[serde(default)]
    pub managed_paths: Vec<String>,
    /// SHA-256 plików w postaci, w jakiej zapisał je launcher (klucz: ścieżka małymi literami).
    /// Inna suma na dysku oznacza, że plik zmienił użytkownik.
    #[serde(default)]
    pub installed_hashes: HashMap<String, String>,
}

impl BarbelModsLocalState {
    fn installed_hash(&self, rel_path: &str) -> Option<&str> {
        self.installed_hashes
            .get(&rel_path.to_ascii_lowercase())
            .map(String::as_str)
    }
}

#[derive(Debug, Clone)]
pub struct BarbelModsDiffResult {
    pub needed: Vec<(String, BarbelModsFileEntry)>,
    pub stale_paths: Vec<String>,
    pub download_bytes: u64,
    /// Pliki zmienione lokalnie, które trzeba skopiować przed nadpisaniem lub usunięciem.
    pub backup_paths: Vec<String>,
    /// Pliki użytkownika z `barbel_wiki/custom/`, które zostają bez zmian.
    pub kept_user_paths: Vec<String>,
}

#[derive(Debug, Clone, Default)]
pub struct BarbelCleanupOutcome {
    pub removed: Vec<String>,
    pub backed_up_files: usize,
    pub backup_dir: Option<PathBuf>,
}

#[derive(Debug, Clone, Default)]
pub struct BarbelModsSyncStats {
    pub written_files: usize,
    pub removed_files: usize,
    pub downloaded_bytes: u64,
    pub kept_user_files: Vec<String>,
    pub backed_up_files: Vec<String>,
    pub backup_dir: Option<PathBuf>,
}

pub fn state_file_name(server_id: &str) -> String {
    let safe_id = if server_id == "ultra" { "ultra" } else { "long" };
    format!("launcher_barbel_mods_{}.json", safe_id)
}

pub fn load_local_barbel_state(
    portable_root: &Path,
    server_id: &str,
) -> Option<BarbelModsLocalState> {
    let path = portable_root.join(state_file_name(server_id));
    let raw = fs::read_to_string(path).ok()?;
    serde_json::from_str::<BarbelModsLocalState>(&raw).ok()
}

pub fn save_local_barbel_state(
    portable_root: &Path,
    server_id: &str,
    state: &BarbelModsLocalState,
) -> Result<(), String> {
    let path = portable_root.join(state_file_name(server_id));
    let json = serde_json::to_string_pretty(state)
        .map_err(|e| format!("Błąd serializacji stanu BarbelMods: {}", e))?;
    atomic_write_file_windows(&path, json.as_bytes())
}

pub fn remove_local_barbel_state(portable_root: &Path, server_id: &str) -> bool {
    let path = portable_root.join(state_file_name(server_id));
    if path.exists() {
        fs::remove_file(&path).is_ok()
    } else {
        false
    }
}

/// Validates and maps a manifest path from `mods-manifest.json` into a safe client-relative path
/// strictly under `mods/xxxotsrc.lua` or `mods/barbel_mods/**`.
///
/// The verified upstream manifest stores paths WITHOUT the `mods/` prefix
/// (e.g. `xxxotsrc.lua`, `barbel_mods/loader.lua`), while an optional leading `mods/`
/// is also tolerated defensively.
pub fn normalize_barbel_mods_rel_path(raw: &str) -> Option<String> {
    let clean = sanitize_relative_path(raw)?;
    let inner = if let Some(rest) = clean.strip_prefix("mods/") {
        rest
    } else if let Some(rest) = clean.strip_prefix("MODS/") {
        rest
    } else {
        clean.as_str()
    };

    if inner.eq_ignore_ascii_case("xxxotsrc.lua") {
        return Some("mods/xxxotsrc.lua".to_string());
    }

    let lower = inner.to_ascii_lowercase();
    if let Some(after) = lower.strip_prefix("barbel_mods/") {
        if !after.is_empty() && !after.ends_with('/') {
            let suffix = &inner["barbel_mods/".len()..];
            return Some(format!("mods/barbel_mods/{}", suffix));
        }
    }

    None
}

/// Strictly validates that a BarbelMods download URL points only to the official
/// `barbeldsgn/xxxOTS-Client-unofficial` repository on GitHub / raw.githubusercontent.com.
pub fn is_allowed_barbel_url(url: &str) -> bool {
    let trimmed = url.trim();
    if trimmed.is_empty()
        || trimmed.chars().any(|c| c.is_whitespace() || c.is_control())
        || trimmed.contains("..")
        || trimmed.contains('\\')
    {
        return false;
    }

    ALLOWED_BARBEL_URL_PREFIXES
        .iter()
        .any(|prefix| trimmed.starts_with(prefix) && trimmed.len() > prefix.len())
}

/// Pliki, które użytkownik edytuje sam: launcher pobiera tylko brakujące i nigdy nie nadpisuje
/// ich, jeśli zostały zmienione.
pub fn is_user_owned_barbel_path(rel_path: &str) -> bool {
    rel_path.to_ascii_lowercase().starts_with(USER_OWNED_PREFIX)
}

fn is_same_as_installed(
    local_state: Option<&BarbelModsLocalState>,
    rel_path: &str,
    actual_sha: &str,
) -> bool {
    local_state
        .and_then(|s| s.installed_hash(rel_path))
        .map(|h| h.eq_ignore_ascii_case(actual_sha))
        .unwrap_or(false)
}

fn new_backup_dir(portable_root: &Path, server_id: &str) -> PathBuf {
    portable_root
        .join(BARBEL_BACKUP_DIR)
        .join(if server_id == "ultra" { "ultra" } else { "long" })
        .join(Local::now().format("%Y-%m-%d_%H-%M-%S-%3f").to_string())
}

/// Kopiuje wskazane pliki klienta do folderu kopii. Zwraca ścieżkę kopii albo `None`, gdy nie
/// było czego kopiować. Każdy błąd przerywa operację, zanim cokolwiek zostanie nadpisane.
fn backup_client_files(
    dest_root: &Path,
    portable_root: &Path,
    server_id: &str,
    rel_paths: &[String],
) -> Result<Option<PathBuf>, String> {
    if rel_paths.is_empty() {
        return Ok(None);
    }
    let backup_dir = new_backup_dir(portable_root, server_id);
    for rel in rel_paths {
        let source = join_safe_path(dest_root, rel)?;
        let target = join_safe_path(&backup_dir, rel)?;
        if let Some(parent) = target.parent() {
            fs::create_dir_all(parent)
                .map_err(|e| format!("Nie można utworzyć folderu kopii zapasowej: {}", e))?;
        }
        fs::copy(&source, &target)
            .map_err(|e| format!("Nie można zrobić kopii zapasowej pliku {}: {}", rel, e))?;
    }
    Ok(Some(backup_dir))
}

fn is_valid_sha256_hex(s: &str) -> bool {
    s.len() == 64 && s.bytes().all(|b| b.is_ascii_hexdigit())
}

pub async fn fetch_barbel_mods_manifest(client: &Client) -> Result<BarbelModsManifestJson, String> {
    let mut resp = client
        .get(BARBEL_MODS_MANIFEST_URL)
        .header(USER_AGENT, launcher_user_agent())
        .header("Cache-Control", "no-cache")
        .timeout(Duration::from_secs(MANIFEST_TIMEOUT_SECS))
        .send()
        .await
        .map_err(|e| format!("Błąd pobierania mods-manifest.json: {}", e))?;

    if !resp.status().is_success() {
        return Err(format!("HTTP {} dla mods-manifest.json", resp.status()));
    }

    if let Some(len) = resp.content_length() {
        if len > MAX_BARBEL_MANIFEST_BYTES {
            return Err("Manifest BarbelMods przekracza limit rozmiaru.".to_string());
        }
    }

    let mut bytes = Vec::with_capacity(
        resp.content_length()
            .unwrap_or(0)
            .min(MAX_BARBEL_MANIFEST_BYTES) as usize,
    );
    while let Some(chunk) = resp
        .chunk()
        .await
        .map_err(|e| format!("Błąd odczytu mods-manifest.json: {}", e))?
    {
        if (bytes.len() as u64).saturating_add(chunk.len() as u64) > MAX_BARBEL_MANIFEST_BYTES {
            return Err("Manifest BarbelMods przekroczył limit rozmiaru.".to_string());
        }
        bytes.extend_from_slice(&chunk);
    }

    let manifest: BarbelModsManifestJson = serde_json::from_slice(&bytes)
        .map_err(|e| format!("Błąd parsowania mods-manifest.json: {}", e))?;

    if manifest.files.is_empty() {
        return Err("Manifest BarbelMods (mods-manifest.json) nie zawiera żadnych plików.".to_string());
    }

    for entry in &manifest.files {
        if normalize_barbel_mods_rel_path(&entry.path).is_none() {
            return Err(format!(
                "Manifest BarbelMods zawiera niedozwoloną ścieżkę: {}",
                entry.path
            ));
        }
        if !is_allowed_barbel_url(&entry.url) {
            return Err(format!(
                "Manifest BarbelMods zawiera niedozwolony URL hosta: {}",
                entry.url
            ));
        }
        if !is_valid_sha256_hex(&entry.sha256) {
            return Err(format!(
                "Manifest BarbelMods zawiera nieprawidłowy SHA-256 dla {}",
                entry.path
            ));
        }
    }

    Ok(manifest)
}

/// Computes SHA-256 diff of BarbelMods files against `dest_root` completely independently of
/// Naroxx's official client version. Works even when the official client has 0 pending changes.
pub fn compute_barbel_mods_diff(
    manifest: &BarbelModsManifestJson,
    dest_root: &Path,
    local_state: Option<&BarbelModsLocalState>,
    cancel: &AtomicBool,
) -> BarbelModsDiffResult {
    let mut needed: Vec<(String, BarbelModsFileEntry)> = Vec::new();
    let mut download_bytes: u64 = 0;
    let mut active_lower: HashSet<String> = HashSet::with_capacity(manifest.files.len());
    let mut backup_paths = Vec::new();
    let mut kept_user_paths = Vec::new();

    for entry in &manifest.files {
        if cancel.load(Ordering::Relaxed) {
            return BarbelModsDiffResult {
                needed: Vec::new(),
                stale_paths: Vec::new(),
                download_bytes: 0,
                backup_paths: Vec::new(),
                kept_user_paths: Vec::new(),
            };
        }

        let Some(rel_path) = normalize_barbel_mods_rel_path(&entry.path) else {
            continue;
        };
        if !is_allowed_barbel_url(&entry.url) {
            continue;
        }
        active_lower.insert(rel_path.to_ascii_lowercase());

        let target = match join_safe_path(dest_root, &rel_path) {
            Ok(p) => p,
            Err(_) => continue,
        };

        if target.is_file() {
            // Pusta suma = plik istnieje, ale nie dał się odczytać; traktujemy go jak zmieniony.
            let actual_sha = sha256_file(&target).unwrap_or_default();
            if actual_sha.eq_ignore_ascii_case(&entry.sha256) {
                continue;
            }
            if !is_same_as_installed(local_state, &rel_path, &actual_sha) {
                if is_user_owned_barbel_path(&rel_path) {
                    kept_user_paths.push(rel_path);
                    continue;
                }
                backup_paths.push(rel_path.clone());
            }
        }

        download_bytes = download_bytes.saturating_add(entry.size);
        needed.push((rel_path, entry.clone()));
    }

    let mut stale_paths = Vec::new();
    if let Some(state) = local_state {
        for prev_raw in &state.managed_paths {
            let Some(prev_rel) = normalize_barbel_mods_rel_path(prev_raw) else {
                continue;
            };
            if !active_lower.contains(&prev_rel.to_ascii_lowercase()) {
                if let Ok(target) = join_safe_path(dest_root, &prev_rel) {
                    if target.is_file() {
                        let actual_sha = sha256_file(&target).unwrap_or_default();
                        if !is_same_as_installed(local_state, &prev_rel, &actual_sha) {
                            if is_user_owned_barbel_path(&prev_rel) {
                                continue;
                            }
                            backup_paths.push(prev_rel.clone());
                        }
                        stale_paths.push(prev_rel);
                    }
                }
            }
        }
    }

    BarbelModsDiffResult {
        needed,
        stale_paths,
        download_bytes,
        backup_paths,
        kept_user_paths,
    }
}

async fn download_barbel_file_with_retry<F>(
    client: &Client,
    url: &str,
    expected_sha256: &str,
    rel_path: &str,
    cancel: &AtomicBool,
    task_abort: &AtomicBool,
    on_chunk: &F,
) -> Result<Vec<u8>, String>
where
    F: Fn(u64),
{
    if !is_allowed_barbel_url(url) {
        return Err(format!(
            "Odrzucono niedozwolony URL podczas pobierania BarbelMods: {}",
            url
        ));
    }

    let backoffs = [500u64, 1500u64, 3000u64];
    let mut task_credited: u64 = 0;

    for attempt in 0..=backoffs.len() {
        if cancel.load(Ordering::Relaxed) {
            return Err("CANCELLED".to_string());
        }
        if task_abort.load(Ordering::Relaxed) {
            return Err("ABORTED".to_string());
        }

        let res = client
            .get(url)
            .header(USER_AGENT, launcher_user_agent())
            .header("Cache-Control", "no-cache")
            .send()
            .await;

        match res {
            Ok(mut resp) => {
                let status = resp.status();
                if status.is_success() {
                    if let Some(len) = resp.content_length() {
                        if len > MAX_BARBEL_FILE_BYTES {
                            return Err(format!(
                                "Plik BarbelMods {} przekracza limit rozmiaru ({} B).",
                                rel_path, MAX_BARBEL_FILE_BYTES
                            ));
                        }
                    }

                    let mut bytes = Vec::with_capacity(
                        resp.content_length()
                            .unwrap_or(0)
                            .min(MAX_BARBEL_FILE_BYTES) as usize,
                    );
                    let mut attempt_read: u64 = 0;
                    let mut read_err: Option<String> = None;
                    loop {
                        if cancel.load(Ordering::Relaxed) {
                            return Err("CANCELLED".to_string());
                        }
                        if task_abort.load(Ordering::Relaxed) {
                            return Err("ABORTED".to_string());
                        }
                        match resp.chunk().await {
                            Ok(Some(chunk)) => {
                                let chunk_len = chunk.len() as u64;
                                if (bytes.len() as u64).saturating_add(chunk_len)
                                    > MAX_BARBEL_FILE_BYTES
                                {
                                    return Err(format!(
                                        "Plik BarbelMods {} przekroczył limit rozmiaru ({} B).",
                                        rel_path, MAX_BARBEL_FILE_BYTES
                                    ));
                                }
                                bytes.extend_from_slice(&chunk);
                                attempt_read = attempt_read.saturating_add(chunk_len);
                                if attempt_read > task_credited {
                                    let delta = attempt_read - task_credited;
                                    task_credited = attempt_read;
                                    on_chunk(delta);
                                }
                            }
                            Ok(None) => break,
                            Err(e) => {
                                read_err = Some(format!(
                                    "Błąd odczytu pliku BarbelMods {}: {}",
                                    rel_path, e
                                ));
                                break;
                            }
                        }
                    }

                    if let Some(err_msg) = read_err {
                        if attempt == backoffs.len() {
                            return Err(err_msg);
                        }
                    } else {
                        let actual_sha = sha256_bytes(&bytes);
                        if actual_sha.eq_ignore_ascii_case(expected_sha256) {
                            return Ok(bytes);
                        }
                        if attempt == backoffs.len() {
                            return Err(format!(
                                "Zły SHA-256 dla pliku BarbelMods: {}",
                                rel_path
                            ));
                        }
                    }
                } else if attempt == backoffs.len() {
                    return Err(format!(
                        "HTTP {} podczas pobierania BarbelMods ({})",
                        status, rel_path
                    ));
                }
            }
            Err(e) => {
                if attempt == backoffs.len() {
                    return Err(format!(
                        "Błąd sieci podczas pobierania BarbelMods ({}): {}",
                        rel_path, e
                    ));
                }
            }
        }

        if attempt < backoffs.len() {
            if cancel.load(Ordering::Relaxed) {
                return Err("CANCELLED".to_string());
            }
            if task_abort.load(Ordering::Relaxed) {
                return Err("ABORTED".to_string());
            }
            tokio::time::sleep(Duration::from_millis(backoffs[attempt])).await;
        }
    }

    Err(format!("Nie udało się pobrać pliku BarbelMods: {}", rel_path))
}

fn prune_empty_dirs_under(dir: &Path, stop_root: &Path) {
    if !dir.is_dir() || !dir.starts_with(stop_root) {
        return;
    }
    if let Ok(entries) = fs::read_dir(dir) {
        for entry in entries.flatten() {
            let p = entry.path();
            if p.is_dir() {
                prune_empty_dirs_under(&p, stop_root);
            }
        }
    }
    if dir != stop_root {
        if let Ok(mut entries) = fs::read_dir(dir) {
            if entries.next().is_none() {
                let _ = fs::remove_dir(dir);
            }
        }
    }
}

/// Synchronizes BarbelMods overlay files into `<dest_root>/mods/` with max 6 parallel downloads,
/// retry/backoff, SHA-256 verification, atomic writes, and cleanup of stale managed files.
pub async fn run_barbel_mods_sync<P>(
    client: &Client,
    manifest: &BarbelModsManifestJson,
    dest_root: &Path,
    portable_root: &Path,
    server_id: &str,
    local_state: Option<&BarbelModsLocalState>,
    cancel: Arc<AtomicBool>,
    on_progress: P,
) -> Result<(BarbelModsSyncStats, BarbelModsLocalState), String>
where
    P: Fn(f64, u64, u64, f64, String) + Send + Sync + 'static,
{
    if cancel.load(Ordering::Relaxed) {
        return Err("CANCELLED".to_string());
    }

    fs::create_dir_all(dest_root.join("mods"))
        .map_err(|e| format!("Nie można utworzyć katalogu mods/: {}", e))?;

    let dest_owned = dest_root.to_path_buf();
    let manifest_clone = manifest.clone();
    let local_clone = local_state.cloned();
    let cancel_diff = cancel.clone();

    let diff = tokio::task::spawn_blocking(move || {
        compute_barbel_mods_diff(
            &manifest_clone,
            &dest_owned,
            local_clone.as_ref(),
            &cancel_diff,
        )
    })
    .await
    .map_err(|e| format!("Błąd analizy diffu BarbelMods: {}", e))?;

    if cancel.load(Ordering::Relaxed) {
        return Err("CANCELLED".to_string());
    }

    let backup_dir = {
        let dest_c = dest_root.to_path_buf();
        let root_c = portable_root.to_path_buf();
        let sid_c = server_id.to_string();
        let paths_c = diff.backup_paths.clone();
        tokio::task::spawn_blocking(move || backup_client_files(&dest_c, &root_c, &sid_c, &paths_c))
            .await
            .map_err(|e| format!("Błąd wątku kopii zapasowej: {}", e))??
    };

    let total_files = diff.needed.len();
    let total_bytes = diff.download_bytes;

    if total_files > 0 {
        on_progress(
            0.0,
            0,
            total_bytes,
            0.0,
            format!("Pobieranie BarbelMods (0/{})...", total_files),
        );

        struct BarbelProgressGate {
            last_emit: Instant,
            max_frac: f64,
            max_bytes: u64,
        }

        let sem = Arc::new(Semaphore::new(BARBEL_MODS_MAX_CONCURRENT));
        let downloaded_acc = Arc::new(AtomicU64::new(0));
        let written_acc = Arc::new(AtomicUsize::new(0));
        let started_at = Instant::now();
        let cb = Arc::new(on_progress);
        let task_abort = Arc::new(AtomicBool::new(false));
        let progress_gate = Arc::new(Mutex::new(BarbelProgressGate {
            last_emit: Instant::now()
                .checked_sub(Duration::from_millis(100))
                .unwrap_or_else(Instant::now),
            max_frac: 0.0,
            max_bytes: 0,
        }));

        let emit_barbel_progress: Arc<dyn Fn(bool) + Send + Sync> = {
            let dl_acc = downloaded_acc.clone();
            let wr_acc = written_acc.clone();
            let cb_c = cb.clone();
            let gate_c = progress_gate.clone();
            Arc::new(move |force: bool| {
                let Ok(mut g) = gate_c.lock() else {
                    return;
                };
                if !force && g.last_emit.elapsed() < Duration::from_millis(45) {
                    return;
                }
                let cur_bytes = dl_acc.load(Ordering::Relaxed);
                let cur_written = wr_acc.load(Ordering::Relaxed);
                let byte_frac = if total_bytes > 0 {
                    (cur_bytes as f64 / total_bytes as f64).clamp(0.0, 1.0)
                } else {
                    1.0
                };
                let file_frac = if total_files > 0 {
                    (cur_written as f64 / total_files as f64).clamp(0.0, 1.0)
                } else {
                    1.0
                };
                let raw_frac = if total_bytes > 0 {
                    (byte_frac * 0.88 + file_frac * 0.12).clamp(0.0, 1.0)
                } else {
                    file_frac
                };
                let mono_frac = if force && cur_written >= total_files {
                    1.0
                } else {
                    raw_frac.max(g.max_frac).clamp(0.0, 1.0)
                };
                let mono_bytes = cur_bytes.min(total_bytes).max(g.max_bytes);
                g.max_frac = mono_frac;
                g.max_bytes = mono_bytes;
                g.last_emit = Instant::now();

                let elapsed = started_at.elapsed().as_secs_f64().max(0.05);
                let speed = (mono_bytes as f64 / 1_048_576.0) / elapsed;
                cb_c(
                    mono_frac,
                    mono_bytes,
                    total_bytes,
                    speed,
                    format!("BarbelMods: ({}/{})", cur_written, total_files),
                );
            })
        };

        let mut handles = Vec::with_capacity(total_files);

        for (rel_path, entry) in diff.needed {
            if cancel.load(Ordering::Relaxed) || task_abort.load(Ordering::Relaxed) {
                break;
            }
            let permit = sem
                .clone()
                .acquire_owned()
                .await
                .map_err(|_| "Błąd semafora pobierania BarbelMods".to_string())?;
            if cancel.load(Ordering::Relaxed) || task_abort.load(Ordering::Relaxed) {
                drop(permit);
                break;
            }
            let client_c = client.clone();
            let dest_c = dest_root.to_path_buf();
            let cancel_c = cancel.clone();
            let abort_c = task_abort.clone();
            let dl_acc = downloaded_acc.clone();
            let wr_acc = written_acc.clone();
            let emit_c = emit_barbel_progress.clone();

            handles.push(tokio::spawn(async move {
                let _permit = permit;
                let res: Result<(), String> = async {
                    if cancel_c.load(Ordering::Relaxed) {
                        return Err("CANCELLED".to_string());
                    }
                    if abort_c.load(Ordering::Relaxed) {
                        return Err("ABORTED".to_string());
                    }

                    let on_chunk = |delta: u64| {
                        dl_acc.fetch_add(delta, Ordering::Relaxed);
                        emit_c(false);
                    };

                    let raw = download_barbel_file_with_retry(
                        &client_c,
                        &entry.url,
                        &entry.sha256,
                        &rel_path,
                        &cancel_c,
                        &abort_c,
                        &on_chunk,
                    )
                    .await?;

                    if cancel_c.load(Ordering::Relaxed) {
                        return Err("CANCELLED".to_string());
                    }
                    if abort_c.load(Ordering::Relaxed) {
                        return Err("ABORTED".to_string());
                    }

                    let target = join_safe_path(&dest_c, &rel_path)?;
                    atomic_write_file_windows(&target, &raw)?;

                    wr_acc.fetch_add(1, Ordering::Relaxed);
                    emit_c(false);
                    Ok(())
                }
                .await;

                if res.is_err() {
                    abort_c.store(true, Ordering::SeqCst);
                }
                res
            }));
        }

        let mut first_err: Option<String> = None;
        let mut saw_aborted = false;
        let mut iter = handles.into_iter();
        while let Some(h) = iter.next() {
            match h.await {
                Ok(Ok(())) => {}
                Ok(Err(e)) if e == "ABORTED" => {
                    task_abort.store(true, Ordering::SeqCst);
                    saw_aborted = true;
                }
                Ok(Err(e)) => {
                    task_abort.store(true, Ordering::SeqCst);
                    first_err = Some(e);
                    for rem in iter {
                        rem.abort();
                        let _ = rem.await;
                    }
                    break;
                }
                Err(e) => {
                    task_abort.store(true, Ordering::SeqCst);
                    first_err = Some(format!("Błąd wątku pobierania BarbelMods: {}", e));
                    for rem in iter {
                        rem.abort();
                        let _ = rem.await;
                    }
                    break;
                }
            }
        }
        if let Some(err) = first_err {
            return Err(err);
        }
        if saw_aborted {
            if cancel.load(Ordering::Relaxed) {
                return Err("CANCELLED".to_string());
            }
            return Err(
                "Pobieranie BarbelMods przerwane z powodu błędu równoległego zadania.".to_string(),
            );
        }
        emit_barbel_progress(true);
    }

    if cancel.load(Ordering::Relaxed) {
        return Err("CANCELLED".to_string());
    }

    let mut removed_files = 0usize;
    for stale_rel in &diff.stale_paths {
        if let Some(norm) = normalize_barbel_mods_rel_path(stale_rel) {
            if let Ok(target) = join_safe_path(dest_root, &norm) {
                if target.is_file() && fs::remove_file(&target).is_ok() {
                    removed_files += 1;
                }
            }
        }
    }

    let barbel_dir = dest_root.join("mods").join("barbel_mods");
    if barbel_dir.is_dir() {
        prune_empty_dirs_under(&barbel_dir, &barbel_dir);
    }

    let mut managed_paths: Vec<String> = manifest
        .files
        .iter()
        .filter_map(|f| normalize_barbel_mods_rel_path(&f.path))
        .collect();
    managed_paths.sort();
    managed_paths.dedup();

    let kept_lower: HashSet<String> = diff
        .kept_user_paths
        .iter()
        .map(|p| p.to_ascii_lowercase())
        .collect();
    let mut installed_hashes = HashMap::with_capacity(manifest.files.len());
    for entry in &manifest.files {
        let Some(key) =
            normalize_barbel_mods_rel_path(&entry.path).map(|p| p.to_ascii_lowercase())
        else {
            continue;
        };
        if !kept_lower.contains(&key) {
            installed_hashes.insert(key, entry.sha256.to_ascii_lowercase());
        } else if let Some(prev) = local_state.and_then(|s| s.installed_hash(&key)) {
            installed_hashes.insert(key, prev.to_string());
        }
    }

    let next_state = BarbelModsLocalState {
        version: manifest.version.clone(),
        tag: manifest.tag.clone(),
        wiki_generated: manifest.wiki_generated.clone(),
        updated_at: Some(Local::now().format("%Y-%m-%d %H:%M").to_string()),
        managed_paths,
        installed_hashes,
    };

    Ok((
        BarbelModsSyncStats {
            written_files: total_files,
            removed_files,
            downloaded_bytes: total_bytes,
            kept_user_files: diff.kept_user_paths,
            backed_up_files: diff.backup_paths,
            backup_dir,
        },
        next_state,
    ))
}

/// Returns true only when genuine BarbelMods artifacts (`mods/barbel_mods/` or local
/// BarbelMods state metadata) exist on disk — never triggering on official `mods/xxxotsrc.lua` alone.
pub fn has_barbel_mods_artifacts(
    dest_root: &Path,
    portable_root: &Path,
    server_id: &str,
) -> bool {
    has_barbel_mods_installed_files(dest_root, portable_root, server_id)
}

/// Returns true only when actual BarbelMods overlay files (`mods/barbel_mods/`) or local
/// BarbelMods state metadata exist on disk (ignores bare official `mods/xxxotsrc.lua`).
pub fn has_barbel_mods_installed_files(
    dest_root: &Path,
    portable_root: &Path,
    server_id: &str,
) -> bool {
    dest_root.join("mods").join("barbel_mods").exists()
        || portable_root.join(state_file_name(server_id)).exists()
}

/// Wybiera pliki, których launcher sam nie zainstalował lub które użytkownik zmienił.
fn collect_user_modified_files(
    dest_root: &Path,
    local_state: Option<&BarbelModsLocalState>,
) -> Vec<String> {
    let managed: HashSet<String> = local_state
        .map(|s| {
            s.managed_paths
                .iter()
                .filter_map(|p| normalize_barbel_mods_rel_path(p))
                .map(|p| p.to_ascii_lowercase())
                .collect()
        })
        .unwrap_or_default();

    let mut candidates = Vec::new();
    for entry in WalkDir::new(dest_root.join("mods").join("barbel_mods"))
        .into_iter()
        .filter_map(|e| e.ok())
        .filter(|e| e.file_type().is_file())
    {
        if let Ok(rel) = entry.path().strip_prefix(dest_root) {
            candidates.push(rel.to_string_lossy().replace('\\', "/"));
        }
    }
    if dest_root.join("mods").join("xxxotsrc.lua").is_file() {
        candidates.push(XXXOTSRC_REL_PATH.to_string());
    }

    candidates.retain(|rel| {
        let recorded = local_state.and_then(|s| s.installed_hash(rel));
        match recorded {
            Some(expected) => sha256_file(&dest_root.join(rel))
                .map(|sha| !sha.eq_ignore_ascii_case(expected))
                .unwrap_or(true),
            // Stan zapisany przez starszy launcher nie zna sum: kopiujemy to, co mogło być zmienione.
            None => {
                is_user_owned_barbel_path(rel)
                    || rel == XXXOTSRC_REL_PATH
                    || !managed.contains(&rel.to_ascii_lowercase())
            }
        }
    });
    candidates
}

/// Removes `mods/barbel_mods/`, local BarbelMods state metadata, and (only when `remove_xxxotsrc`
/// is true) `mods/xxxotsrc.lua` for a single server folder without touching player configs or other
/// mods. Files added or edited by the player are first copied to `barbel_mods_backup/`.
pub fn cleanup_barbel_mods_for_server(
    dest_root: &Path,
    portable_root: &Path,
    server_id: &str,
    remove_xxxotsrc: bool,
) -> Result<BarbelCleanupOutcome, String> {
    let mut outcome = BarbelCleanupOutcome::default();
    let mods_dir = dest_root.join("mods");
    let barbel_dir: PathBuf = mods_dir.join("barbel_mods");

    if has_barbel_mods_installed_files(dest_root, portable_root, server_id) {
        let local_state = load_local_barbel_state(portable_root, server_id);
        let to_backup = collect_user_modified_files(dest_root, local_state.as_ref());
        outcome.backup_dir = backup_client_files(dest_root, portable_root, server_id, &to_backup)?;
        outcome.backed_up_files = to_backup.len();
    }

    if barbel_dir.exists() {
        fs::remove_dir_all(&barbel_dir).map_err(|e| {
            format!(
                "Nie udało się usunąć folderu {}: {}",
                barbel_dir.display(),
                e
            )
        })?;
        outcome.removed.push("mods/barbel_mods".to_string());
    }

    if remove_xxxotsrc {
        let rc_file: PathBuf = mods_dir.join("xxxotsrc.lua");
        if rc_file.exists() {
            fs::remove_file(&rc_file).map_err(|e| {
                format!("Nie udało się usunąć pliku {}: {}", rc_file.display(), e)
            })?;
            outcome.removed.push(XXXOTSRC_REL_PATH.to_string());
        }
    }

    if remove_local_barbel_state(portable_root, server_id) {
        outcome.removed.push(state_file_name(server_id));
    }

    Ok(outcome)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalizes_verified_manifest_paths_into_mods_dir() {
        assert_eq!(
            normalize_barbel_mods_rel_path("xxxotsrc.lua").as_deref(),
            Some("mods/xxxotsrc.lua")
        );
        assert_eq!(
            normalize_barbel_mods_rel_path("barbel_mods/loader.lua").as_deref(),
            Some("mods/barbel_mods/loader.lua")
        );
        assert_eq!(
            normalize_barbel_mods_rel_path("mods/barbel_mods/barbel_wiki/barbel_wiki.lua")
                .as_deref(),
            Some("mods/barbel_mods/barbel_wiki/barbel_wiki.lua")
        );
    }

    #[test]
    fn rejects_traversal_and_paths_outside_barbel_mods() {
        assert!(normalize_barbel_mods_rel_path("../init.lua").is_none());
        assert!(normalize_barbel_mods_rel_path("barbel_mods/../../evil.exe").is_none());
        assert!(normalize_barbel_mods_rel_path("mods/other_mod/init.lua").is_none());
        assert!(normalize_barbel_mods_rel_path("config.otml").is_none());
        assert!(normalize_barbel_mods_rel_path("C:/Windows/win.ini").is_none());
    }

    #[test]
    fn enforces_strict_url_host_whitelist() {
        assert!(is_allowed_barbel_url(
            "https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/v0.0.1/xxxotsrc.lua"
        ));
        assert!(is_allowed_barbel_url(
            "https://github.com/barbeldsgn/xxxOTS-Client-unofficial/releases/latest/download/mods-manifest.json"
        ));
        assert!(!is_allowed_barbel_url(
            "https://raw.githubusercontent.com/attacker/xxxOTS-Client-unofficial/main/xxxotsrc.lua"
        ));
        assert!(!is_allowed_barbel_url(
            "http://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/v0.0.1/xxxotsrc.lua"
        ));
        assert!(!is_allowed_barbel_url(
            "https://evil.example/barbeldsgn/xxxOTS-Client-unofficial/xxxotsrc.lua"
        ));
    }

    #[test]
    fn has_barbel_mods_artifacts_ignores_bare_official_xxxotsrc() {
        let base = std::env::temp_dir().join(format!("xxxots_bm_test_{}", uuid::Uuid::new_v4()));
        let client_dir = base.join("XXXOTS-OTClient");
        let mods_dir = client_dir.join("mods");
        fs::create_dir_all(&mods_dir).ok();
        fs::write(mods_dir.join("xxxotsrc.lua"), b"-- official baseline").ok();

        assert!(!has_barbel_mods_artifacts(&client_dir, &base, "long"));

        fs::create_dir_all(mods_dir.join("barbel_mods")).ok();
        assert!(has_barbel_mods_artifacts(&client_dir, &base, "long"));

        let _ = fs::remove_dir_all(&base);
    }

    const CUSTOM_MANIFEST: &str = "mods/barbel_mods/barbel_wiki/custom/custom_manifest.lua";
    const LOADER: &str = "mods/barbel_mods/loader.lua";

    fn put(root: &Path, rel: &str, data: &str) {
        let path = root.join(rel);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, data).unwrap();
    }

    fn manifest_of(files: &[(&str, &str)]) -> BarbelModsManifestJson {
        BarbelModsManifestJson {
            version: "2.0.0".to_string(),
            tag: None,
            wiki_generated: None,
            file_count: None,
            total_size: None,
            files: files
                .iter()
                .map(|(path, data)| BarbelModsFileEntry {
                    path: path.to_string(),
                    sha256: sha256_bytes(data.as_bytes()),
                    size: data.len() as u64,
                    url: format!("{}v2/{}", ALLOWED_BARBEL_URL_PREFIXES[0], path),
                })
                .collect(),
        }
    }

    fn state_of(files: &[(&str, &str)]) -> BarbelModsLocalState {
        BarbelModsLocalState {
            version: "1.0.0".to_string(),
            managed_paths: files.iter().map(|(p, _)| p.to_string()).collect(),
            installed_hashes: files
                .iter()
                .map(|(p, d)| (p.to_ascii_lowercase(), sha256_bytes(d.as_bytes())))
                .collect(),
            ..Default::default()
        }
    }

    fn temp_base() -> (PathBuf, PathBuf) {
        let base = std::env::temp_dir().join(format!("xxxots_bm_{}", uuid::Uuid::new_v4()));
        let client = base.join("XXXOTS-OTClient");
        fs::create_dir_all(&client).unwrap();
        (base, client)
    }

    #[test]
    fn edited_custom_files_are_kept_and_do_not_require_update() {
        let (base, client) = temp_base();
        put(&client, CUSTOM_MANIFEST, "moja baza");
        put(&client, LOADER, "v2");
        let cancel = AtomicBool::new(false);
        let manifest = manifest_of(&[(CUSTOM_MANIFEST, "z serwera"), (LOADER, "v2")]);

        for state in [None, Some(state_of(&[(CUSTOM_MANIFEST, "stara wersja")]))] {
            let diff = compute_barbel_mods_diff(&manifest, &client, state.as_ref(), &cancel);
            assert!(diff.needed.is_empty());
            assert!(diff.backup_paths.is_empty());
            assert_eq!(diff.kept_user_paths, vec![CUSTOM_MANIFEST]);
        }

        // Brakujący plik jest pobierany, a nietknięty przez użytkownika dostaje nową wersję.
        fs::remove_file(client.join(CUSTOM_MANIFEST)).unwrap();
        let diff = compute_barbel_mods_diff(&manifest, &client, None, &cancel);
        assert_eq!(diff.needed.len(), 1);
        put(&client, CUSTOM_MANIFEST, "v1");
        let state = state_of(&[(CUSTOM_MANIFEST, "v1")]);
        let diff = compute_barbel_mods_diff(&manifest, &client, Some(&state), &cancel);
        assert_eq!(diff.needed.len(), 1);
        assert!(diff.kept_user_paths.is_empty());
        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn stale_custom_files_edited_by_user_are_not_removed() {
        let (base, client) = temp_base();
        put(&client, CUSTOM_MANIFEST, "moja baza");
        put(&client, LOADER, "zmieniony");
        let state = state_of(&[(CUSTOM_MANIFEST, "v1"), (LOADER, "v1")]);
        let diff = compute_barbel_mods_diff(
            &manifest_of(&[]),
            &client,
            Some(&state),
            &AtomicBool::new(false),
        );
        assert_eq!(diff.stale_paths, vec![LOADER]);
        assert_eq!(diff.backup_paths, vec![LOADER]);
        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn locally_modified_files_are_backed_up_before_overwrite() {
        let (base, client) = temp_base();
        put(&client, LOADER, "moje zmiany");
        put(&client, "mods/xxxotsrc.lua", "v1");
        let state = state_of(&[(LOADER, "v1"), ("mods/xxxotsrc.lua", "v1")]);
        let manifest = manifest_of(&[(LOADER, "v2"), ("mods/xxxotsrc.lua", "v2")]);
        let diff =
            compute_barbel_mods_diff(&manifest, &client, Some(&state), &AtomicBool::new(false));
        assert_eq!(diff.needed.len(), 2);
        assert_eq!(diff.backup_paths, vec![LOADER]);

        let dir = backup_client_files(&client, &base, "long", &diff.backup_paths)
            .unwrap()
            .unwrap();
        assert_eq!(fs::read_to_string(dir.join(LOADER)).unwrap(), "moje zmiany");
        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn cleanup_moves_user_files_to_backup() {
        let (base, client) = temp_base();
        let own_db = "mods/barbel_mods/barbel_wiki/custom/moja-baza.lua";
        put(&client, CUSTOM_MANIFEST, "moja baza");
        put(&client, own_db, "dane");
        put(&client, LOADER, "v1");
        put(&client, "mods/xxxotsrc.lua", "v1");
        let files = [(CUSTOM_MANIFEST, "v1"), (LOADER, "v1"), ("mods/xxxotsrc.lua", "v1")];
        save_local_barbel_state(&base, "long", &state_of(&files)).unwrap();

        let outcome = cleanup_barbel_mods_for_server(&client, &base, "long", true).unwrap();
        let dir = outcome.backup_dir.unwrap();
        assert_eq!(outcome.backed_up_files, 2);
        assert_eq!(fs::read_to_string(dir.join(CUSTOM_MANIFEST)).unwrap(), "moja baza");
        assert_eq!(fs::read_to_string(dir.join(own_db)).unwrap(), "dane");
        assert!(!dir.join(LOADER).exists());
        assert!(!client.join("mods/barbel_mods").exists());
        assert!(!client.join("mods/xxxotsrc.lua").exists());
        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn state_written_by_older_launcher_still_loads() {
        let old = r#"{"version":"1.0.0","managedPaths":["mods/barbel_mods/loader.lua"]}"#;
        let state: BarbelModsLocalState = serde_json::from_str(old).unwrap();
        assert!(state.installed_hashes.is_empty());
    }
}

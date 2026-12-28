use crate::models::{
    FileManifestJson, LauncherConfigJson, OtClientConfigJson, RemoteFileEntry,
};
use crate::protection::ProtectionMatcher;
use flate2::read::{DeflateDecoder, GzDecoder};
use reqwest::header::{RANGE, USER_AGENT};
use reqwest::Client;
use sha2::{Digest, Sha256};
use std::collections::HashSet;
use std::fs::{self, File};
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::sync::Semaphore;
use uuid::Uuid;
use walkdir::WalkDir;

pub fn launcher_user_agent() -> String {
    format!("XXXOTS-Windows-Launcher/{}", crate::LAUNCHER_VERSION)
}
const EMPTY_SHA256: &str = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855";
const BATCH_MAX_GAP_BYTES: u64 = 65_536;
const BATCH_MAX_SIZE_BYTES: u64 = 8_388_608;
const MAX_CONCURRENT_DOWNLOADS: usize = 6;
const MAX_GUNZIP_SIZE: usize = 268_435_456;
const MAX_LAUNCHER_JSON_BYTES: u64 = 2 * 1024 * 1024;
const MAX_FILES_GZ_BYTES: u64 = 64 * 1024 * 1024;
const MAX_SINGLE_ENTRY_BYTES: u64 = 512 * 1024 * 1024;
const MAX_FULL_ZIP_BYTES: u64 = 2 * 1024 * 1024 * 1024;
const MAX_VEC_PREALLOC_BYTES: usize = 16 * 1024 * 1024;
const MAX_REL_PATH_LEN: usize = 1024;
const MOVE_RETRY_ATTEMPTS: usize = 8;
const MOVE_RETRY_DELAY_MS: u64 = 250;
const LAUNCHER_JSON_TIMEOUT_SECS: u64 = 15;
const FILES_GZ_TIMEOUT_SECS: u64 = 90;
/// Powyżej tylu plików do usunięcia aktualizacja pyta użytkownika o zgodę.
const REMOVALS_WITHOUT_CONFIRMATION: usize = 100;
const MAX_REMOVED_NAMES_IN_LOG: usize = 60;
const REMOVALS_SAMPLE_LEN: usize = 5;

#[derive(Debug)]
pub enum DeltaError {
    /// Aktualizacja chce usunąć podejrzanie dużo plików i nic jeszcze nie zmieniła na dysku.
    NeedsRemovalConfirmation { count: usize, sample: Vec<String> },
    Failed(String),
}

impl From<String> for DeltaError {
    fn from(err: String) -> Self {
        Self::Failed(err)
    }
}

#[derive(Debug, Clone)]
pub struct RangeBatch {
    pub start: u64,
    pub end: u64,
    pub entries: Vec<RemoteFileEntry>,
}

#[derive(Debug, Clone)]
pub struct DeltaSyncStats {
    pub written_files: usize,
    pub removed_files: usize,
    pub skipped_protected: usize,
    pub downloaded_bytes: u64,
}

pub fn build_http_client() -> Result<Client, String> {
    Client::builder()
        .user_agent(launcher_user_agent())
        .connect_timeout(Duration::from_secs(20))
        .timeout(Duration::from_secs(900))
        .pool_max_idle_per_host(MAX_CONCURRENT_DOWNLOADS)
        .build()
        .map_err(|e| format!("Błąd inicjalizacji klienta HTTP: {}", e))
}

pub fn sha256_bytes(data: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(data);
    hex::encode(hasher.finalize())
}

pub fn sha256_file(path: &Path) -> io::Result<String> {
    let mut file = File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = vec![0u8; 1024 * 1024];
    loop {
        let n = file.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(hex::encode(hasher.finalize()))
}

pub fn sanitize_relative_path(raw: &str) -> Option<String> {
    if raw.contains('\0') {
        return None;
    }
    let replaced = raw.replace('\\', "/");
    let mut clean: Vec<&str> = Vec::new();
    for seg in replaced.split('/') {
        if seg.is_empty() || seg == "." {
            continue;
        }
        if seg == ".." || seg.contains('\0') {
            return None;
        }
        if clean.is_empty() && seg.len() >= 2 {
            let bytes = seg.as_bytes();
            if bytes[1] == b':' && bytes[0].is_ascii_alphabetic() {
                return None;
            }
        }
        clean.push(seg);
    }
    if clean.is_empty() {
        return None;
    }
    let joined = clean.join("/");
    if joined.is_empty() || joined.len() > MAX_REL_PATH_LEN {
        return None;
    }
    Some(joined)
}

pub fn sanitize_folder_name(raw: Option<&str>, fallback: &str) -> String {
    match raw {
        Some(name)
            if !name.is_empty()
                && name != "."
                && name != ".."
                && !name.contains('/')
                && !name.contains('\\')
                && !name.contains(':')
                && !name.contains('\0') =>
        {
            name.to_string()
        }
        _ => fallback.to_string(),
    }
}

pub fn join_safe_path(root: &Path, rel: &str) -> Result<PathBuf, String> {
    let clean = sanitize_relative_path(rel)
        .ok_or_else(|| format!("Nieprawidłowa ścieżka względna: {}", rel))?;
    let mut target = root.to_path_buf();
    for part in clean.split('/') {
        target.push(part);
    }
    if !target.starts_with(root) || target == root {
        return Err(format!("Ścieżka poza katalogiem docelowym: {}", rel));
    }
    Ok(target)
}

pub fn validate_remote_https_url(raw: &str) -> Result<(), String> {
    let trimmed = raw.trim();
    if !trimmed.starts_with("https://")
        || trimmed.len() <= 8
        || trimmed.chars().any(|c| c.is_whitespace() || c.is_control())
    {
        return Err(format!("Nieprawidłowy lub niezabezpieczony URL: {}", raw));
    }
    Ok(())
}

pub(crate) async fn read_response_bytes_bounded(
    mut resp: reqwest::Response,
    max_bytes: u64,
    label: &str,
) -> Result<Vec<u8>, String> {
    if let Some(len) = resp.content_length() {
        if len > max_bytes {
            return Err(format!(
                "Plik {} przekracza dopuszczalny limit rozmiaru ({} B).",
                label, max_bytes
            ));
        }
    }
    let prealloc = resp
        .content_length()
        .unwrap_or(0)
        .min(MAX_VEC_PREALLOC_BYTES as u64) as usize;
    let mut buf = Vec::with_capacity(prealloc);
    while let Some(chunk) = resp
        .chunk()
        .await
        .map_err(|e| format!("Błąd odczytu {}: {}", label, e))?
    {
        if (buf.len() as u64).saturating_add(chunk.len() as u64) > max_bytes {
            return Err(format!(
                "Plik {} przekroczył dopuszczalny limit rozmiaru ({} B).",
                label, max_bytes
            ));
        }
        buf.extend_from_slice(&chunk);
    }
    Ok(buf)
}

pub async fn fetch_launcher_config(
    client: &Client,
    url: &str,
) -> Result<OtClientConfigJson, String> {
    validate_remote_https_url(url)?;
    let resp = client
        .get(url)
        .header("Cache-Control", "no-cache")
        .timeout(Duration::from_secs(LAUNCHER_JSON_TIMEOUT_SECS))
        .send()
        .await
        .map_err(|e| format!("Błąd pobierania launcher.json: {}", e))?;

    if !resp.status().is_success() {
        return Err(format!("HTTP {} dla launcher.json", resp.status()));
    }

    let bytes = read_response_bytes_bounded(resp, MAX_LAUNCHER_JSON_BYTES, "launcher.json").await?;

    let cfg: LauncherConfigJson = serde_json::from_slice(&bytes)
        .map_err(|e| format!("Błąd parsowania launcher.json: {}", e))?;

    validate_remote_https_url(&cfg.otclient.url)?;
    if let Some(ref files_url) = cfg.otclient.files_url {
        if !files_url.trim().is_empty() {
            validate_remote_https_url(files_url)?;
        }
    }

    Ok(cfg.otclient)
}

pub async fn fetch_gzip_manifest(
    client: &Client,
    url: &str,
    expected_sha256: Option<&str>,
) -> Result<FileManifestJson, String> {
    validate_remote_https_url(url)?;
    let resp = client
        .get(url)
        .header("Cache-Control", "no-cache")
        .timeout(Duration::from_secs(FILES_GZ_TIMEOUT_SECS))
        .send()
        .await
        .map_err(|e| format!("Błąd pobierania .files.gz: {}", e))?;

    if !resp.status().is_success() {
        return Err(format!("HTTP {} dla .files.gz", resp.status()));
    }

    let gz_bytes = read_response_bytes_bounded(resp, MAX_FILES_GZ_BYTES, ".files.gz").await?;

    if let Some(exp) = expected_sha256 {
        if !exp.is_empty() {
            let actual = sha256_bytes(&gz_bytes);
            if !actual.eq_ignore_ascii_case(exp) {
                return Err("Niezgodny SHA-256 dla .files.gz".to_string());
            }
        }
    }

    let mut decoder = GzDecoder::new(&gz_bytes[..]);
    let mut json_buf = Vec::new();
    decoder
        .by_ref()
        .take((MAX_GUNZIP_SIZE + 1) as u64)
        .read_to_end(&mut json_buf)
        .map_err(|e| format!("Błąd dekompresji .files.gz: {}", e))?;

    if json_buf.len() > MAX_GUNZIP_SIZE {
        return Err("Rozpakowany manifest przekracza limit rozmiaru".to_string());
    }

    let mut manifest: FileManifestJson = serde_json::from_slice(&json_buf)
        .map_err(|e| format!("Błąd parsowania JSON manifestu: {}", e))?;

    let mut normalized_files = Vec::with_capacity(manifest.files.len());
    for entry in manifest.files {
        let norm_p = sanitize_relative_path(&entry.p)
            .ok_or_else(|| format!("Nieprawidłowa ścieżka w manifescie: {}", entry.p))?;
        if entry.h.is_empty() {
            return Err(format!("Brak sumy SHA-256 dla: {}", norm_p));
        }
        if entry.m != 0 && entry.m != 8 {
            return Err(format!("Nieobsługiwana metoda kompresji {} dla {}", entry.m, norm_p));
        }
        if entry.m == 0 && entry.c != entry.s {
            return Err(format!("Niespójny rozmiar store dla: {}", norm_p));
        }
        if entry.s > 0 && entry.c == 0 {
            return Err(format!("Zerowy rozmiar skompresowany dla: {}", norm_p));
        }
        normalized_files.push(RemoteFileEntry {
            p: norm_p,
            s: entry.s,
            h: entry.h,
            o: entry.o,
            c: entry.c,
            m: entry.m,
        });
    }
    manifest.files = normalized_files;
    validate_manifest_completeness(&manifest)?;

    if let Some(dirs) = manifest.empty_dirs {
        manifest.empty_dirs = Some(
            dirs.into_iter()
                .filter_map(|d| sanitize_relative_path(&d))
                .collect(),
        );
    }

    Ok(manifest)
}

/// Odrzuca pustą lub obciętą listę plików — sprzątanie według niej usunęłoby klienta gry.
fn validate_manifest_completeness(manifest: &FileManifestJson) -> Result<(), String> {
    if manifest.files.is_empty() {
        return Err("Lista plików z serwera (.files.gz) jest pusta.".to_string());
    }
    let has_init = manifest.files.iter().any(|f| f.p.eq_ignore_ascii_case("init.lua"));
    let has_exe = manifest
        .files
        .iter()
        .any(|f| !f.p.contains('/') && f.p.to_ascii_lowercase().ends_with(".exe"));
    if !has_init || !has_exe {
        return Err(
            "Lista plików z serwera (.files.gz) jest niekompletna (brak init.lua lub pliku .exe gry)."
                .to_string(),
        );
    }
    Ok(())
}

fn to_rel_display(path: &Path, root: &Path) -> String {
    path.strip_prefix(root)
        .unwrap_or(path)
        .to_string_lossy()
        .replace('\\', "/")
}

/// Computes which manifest files must be downloaded/updated on disk while skipping
/// existing files protected by `do_not_modify`.
pub fn compute_needed_entries(
    manifest: &FileManifestJson,
    dest_root: &Path,
    matcher: &ProtectionMatcher,
    cancel: &AtomicBool,
) -> (Vec<RemoteFileEntry>, usize) {
    let mut needed = Vec::new();
    let mut protected_skipped = 0usize;

    for entry in &manifest.files {
        if cancel.load(Ordering::Relaxed) {
            return (Vec::new(), protected_skipped);
        }

        let target = match join_safe_path(dest_root, &entry.p) {
            Ok(p) => p,
            Err(_) => continue,
        };

        let exists = target.is_file();
        if matcher.should_skip_modify(&entry.p, exists) {
            protected_skipped += 1;
            continue;
        }

        if !exists {
            needed.push(entry.clone());
            continue;
        }

        if let Ok(meta) = fs::metadata(&target) {
            if meta.len() == entry.s {
                if let Ok(actual_sha) = sha256_file(&target) {
                    if actual_sha.eq_ignore_ascii_case(&entry.h) {
                        continue;
                    }
                }
            }
        }

        needed.push(entry.clone());
    }

    (needed, protected_skipped)
}

fn find_removable_extra_files(
    manifest: &FileManifestJson,
    dest_root: &Path,
    matcher: &ProtectionMatcher,
) -> Vec<PathBuf> {
    let mut known: HashSet<String> = HashSet::with_capacity(manifest.files.len());
    for f in &manifest.files {
        known.insert(f.p.to_ascii_lowercase());
    }

    let mut extra = Vec::new();
    if !dest_root.exists() {
        return extra;
    }

    for entry in WalkDir::new(dest_root).into_iter().filter_map(|e| e.ok()) {
        if !entry.file_type().is_file() {
            continue;
        }
        let path = entry.path();
        let rel = match path.strip_prefix(dest_root) {
            Ok(r) => r.to_string_lossy().replace('\\', "/"),
            Err(_) => continue,
        };
        if rel.starts_with('.') || rel.contains(".tmp-") {
            continue;
        }
        if known.contains(&rel.to_ascii_lowercase()) {
            continue;
        }
        if matcher.should_skip_delete(&rel) {
            continue;
        }
        extra.push(path.to_path_buf());
    }

    extra
}

async fn resolve_redirect_url(client: &Client, zip_url: &str) -> String {
    let resp = client
        .get(zip_url)
        .header(USER_AGENT, launcher_user_agent())
        .header(RANGE, "bytes=0-0")
        .send()
        .await;

    match resp {
        Ok(r) => r.url().to_string(),
        Err(_) => zip_url.to_string(),
    }
}

async fn fetch_range_streaming<F>(
    client: &Client,
    cdn_url: &str,
    zip_url: &str,
    start: u64,
    end: u64,
    cancel: &AtomicBool,
    task_abort: &AtomicBool,
    on_chunk: &F,
) -> Result<Vec<u8>, String>
where
    F: Fn(u64) + Send + Sync,
{
    let expected_len = (end - start + 1) as usize;
    let range_header = format!("bytes={}-{}", start, end);
    let mut current_url = cdn_url.to_string();
    let mut re_resolved = false;
    let backoffs = [600u64, 1800u64, 3000u64];
    // High-water mark for this task so retries never double-count or move progress backwards.
    let mut task_credited: u64 = 0;

    for attempt in 0..=backoffs.len() {
        if cancel.load(Ordering::Relaxed) {
            return Err("CANCELLED".to_string());
        }
        if task_abort.load(Ordering::Relaxed) {
            return Err("ABORTED".to_string());
        }

        let res = client
            .get(&current_url)
            .header(USER_AGENT, launcher_user_agent())
            .header(RANGE, &range_header)
            .send()
            .await;

        match res {
            Ok(mut resp) => {
                let status = resp.status();
                if status.as_u16() == 206 {
                    let mut buf = Vec::with_capacity(expected_len.min(MAX_VEC_PREALLOC_BYTES));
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
                                buf.extend_from_slice(&chunk);
                                if buf.len() > expected_len {
                                    read_err = Some(format!(
                                        "Otrzymano {} B zamiast {} B",
                                        buf.len(),
                                        expected_len
                                    ));
                                    break;
                                }
                                let pos = (buf.len() as u64).min(expected_len as u64);
                                if pos > task_credited {
                                    let delta = pos - task_credited;
                                    task_credited = pos;
                                    on_chunk(delta);
                                }
                            }
                            Ok(None) => break,
                            Err(e) => {
                                read_err = Some(format!("Błąd odczytu fragmentu HTTP: {}", e));
                                break;
                            }
                        }
                    }

                    if read_err.is_none() && buf.len() == expected_len {
                        return Ok(buf);
                    }
                    if attempt == backoffs.len() {
                        return Err(read_err.unwrap_or_else(|| {
                            format!("Otrzymano {} B zamiast {} B", buf.len(), expected_len)
                        }));
                    }
                } else if matches!(status.as_u16(), 401 | 403 | 410) && !re_resolved {
                    re_resolved = true;
                    current_url = resolve_redirect_url(client, zip_url).await;
                    continue;
                } else if attempt == backoffs.len() {
                    return Err(format!("Oczekiwano HTTP 206, otrzymano {}", status));
                }
            }
            Err(e) => {
                if attempt == backoffs.len() {
                    return Err(format!("Błąd sieci podczas pobierania delty: {}", e));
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

    Err("Nie udało się pobrać fragmentu paczki".to_string())
}

async fn fetch_range_with_retry(
    client: &Client,
    cdn_url: &str,
    zip_url: &str,
    start: u64,
    end: u64,
    cancel: &AtomicBool,
    task_abort: &AtomicBool,
) -> Result<Vec<u8>, String> {
    fetch_range_streaming(
        client,
        cdn_url,
        zip_url,
        start,
        end,
        cancel,
        task_abort,
        &|_| {},
    )
    .await
}

/// Lock-safe Windows atomic file replacement with retry backoff for antivirus/file locks.
pub fn atomic_write_file_windows(target: &Path, data: &[u8]) -> Result<(), String> {
    if let Some(parent) = target.parent() {
        fs::create_dir_all(parent)
            .map_err(|e| format!("Nie można utworzyć katalogu {}: {}", parent.display(), e))?;
    }

    let file_name = target
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("file");
    let tmp_path = target.with_file_name(format!(".{}.tmp-{}", file_name, Uuid::new_v4()));

    let write_res = (|| -> io::Result<()> {
        let mut f = File::create(&tmp_path)?;
        f.write_all(data)?;
        f.sync_all()?;
        Ok(())
    })();

    if let Err(e) = write_res {
        let _ = fs::remove_file(&tmp_path);
        return Err(format!("Błąd zapisu pliku tymczasowego {}: {}", file_name, e));
    }

    let bak_path = target.with_file_name(format!(".{}.bak-{}", file_name, Uuid::new_v4()));
    let mut last_err: Option<io::Error> = None;

    for attempt in 1..=MOVE_RETRY_ATTEMPTS {
        if !target.exists() {
            match fs::rename(&tmp_path, target) {
                Ok(()) => return Ok(()),
                Err(e) => {
                    last_err = Some(e);
                }
            }
        } else {
            if let Ok(mut perms) = fs::metadata(target).map(|m| m.permissions()) {
                if perms.readonly() {
                    perms.set_readonly(false);
                    let _ = fs::set_permissions(target, perms);
                }
            }

            // Try direct atomic rename first (succeeds on Unix; on Windows falls through to backup swap)
            if fs::rename(&tmp_path, target).is_ok() {
                return Ok(());
            }

            // Safe Windows swap: move target -> bak, move tmp -> target, rollback bak -> target on failure
            let _ = fs::remove_file(&bak_path);
            match fs::rename(target, &bak_path) {
                Ok(()) => match fs::rename(&tmp_path, target) {
                    Ok(()) => {
                        let _ = fs::remove_file(&bak_path);
                        return Ok(());
                    }
                    Err(e) => {
                        let _ = fs::rename(&bak_path, target);
                        last_err = Some(e);
                    }
                },
                Err(e) => {
                    last_err = Some(e);
                }
            }
        }

        if attempt < MOVE_RETRY_ATTEMPTS {
            std::thread::sleep(Duration::from_millis(MOVE_RETRY_DELAY_MS));
        }
    }

    let _ = fs::remove_file(&tmp_path);
    if target.exists() {
        let _ = fs::remove_file(&bak_path);
    }
    if let Some(e) = last_err {
        Err(format!(
            "Nie można podmienić pliku {} (zamknij grę i spróbuj ponownie): {}",
            file_name, e
        ))
    } else {
        Err(format!("Nie można podmienić pliku {}", file_name))
    }
}

fn inflate_entry(slice: &[u8], entry: &RemoteFileEntry) -> Result<Vec<u8>, String> {
    if entry.s > MAX_SINGLE_ENTRY_BYTES {
        return Err(format!(
            "Plik {} przekracza dopuszczalny limit rozmiaru ({} B)",
            entry.p, MAX_SINGLE_ENTRY_BYTES
        ));
    }

    let raw = if entry.m == 0 {
        slice.to_vec()
    } else if entry.m == 8 {
        let decoder = DeflateDecoder::new(slice);
        let prealloc = (entry.s as usize).min(MAX_VEC_PREALLOC_BYTES);
        let mut out = Vec::with_capacity(prealloc);
        decoder
            .take(entry.s.saturating_add(1))
            .read_to_end(&mut out)
            .map_err(|e| format!("Błąd dekompresji {}: {}", entry.p, e))?;
        out
    } else {
        return Err(format!(
            "Nieobsługiwana metoda kompresji {} dla {}",
            entry.m, entry.p
        ));
    };

    if raw.len() as u64 != entry.s {
        return Err(format!(
            "Niezgodny rozmiar po dekompresji {} ({} B != {} B)",
            entry.p,
            raw.len(),
            entry.s
        ));
    }

    let hash = sha256_bytes(&raw);
    if !hash.eq_ignore_ascii_case(&entry.h) {
        return Err(format!("Zły SHA-256 dla {}", entry.p));
    }

    Ok(raw)
}

async fn download_large_entry<F>(
    client: &Client,
    cdn_url: &str,
    zip_url: &str,
    entry: &RemoteFileEntry,
    dest_root: &Path,
    cancel: &AtomicBool,
    task_abort: &AtomicBool,
    downloaded_acc: &AtomicU64,
    on_progress: &F,
) -> Result<(), String>
where
    F: Fn(u64, usize) + Send + Sync,
{
    if entry.c > MAX_SINGLE_ENTRY_BYTES || entry.s > MAX_SINGLE_ENTRY_BYTES {
        return Err(format!(
            "Plik {} przekracza dopuszczalny limit rozmiaru ({} B)",
            entry.p, MAX_SINGLE_ENTRY_BYTES
        ));
    }
    let target = join_safe_path(dest_root, &entry.p)?;
    let mut compressed = Vec::with_capacity((entry.c as usize).min(MAX_VEC_PREALLOC_BYTES));
    let mut offset = 0u64;

    while offset < entry.c {
        if cancel.load(Ordering::Relaxed) {
            return Err("CANCELLED".to_string());
        }
        if task_abort.load(Ordering::Relaxed) {
            return Err("ABORTED".to_string());
        }
        let chunk_len = BATCH_MAX_SIZE_BYTES.min(entry.c - offset);
        let start = entry
            .o
            .checked_add(offset)
            .ok_or_else(|| format!("Przepełnienie offsetu dla {}", entry.p))?;
        let end = start
            .checked_add(chunk_len)
            .and_then(|v| v.checked_sub(1))
            .ok_or_else(|| format!("Przepełnienie zakresu dla {}", entry.p))?;
        let on_chunk_cb = |delta: u64| {
            let new_total = downloaded_acc.fetch_add(delta, Ordering::Relaxed) + delta;
            on_progress(new_total, 0);
        };
        let chunk = fetch_range_streaming(
            client,
            cdn_url,
            zip_url,
            start,
            end,
            cancel,
            task_abort,
            &on_chunk_cb,
        )
        .await?;
        compressed.extend_from_slice(&chunk);
        offset += chunk_len;
    }

    if cancel.load(Ordering::Relaxed) {
        return Err("CANCELLED".to_string());
    }
    if task_abort.load(Ordering::Relaxed) {
        return Err("ABORTED".to_string());
    }

    let raw = inflate_entry(&compressed, entry)?;
    atomic_write_file_windows(&target, &raw)?;
    Ok(())
}

/// Downloads, decompresses, and SHA-256-verifies only the explicitly specified official
/// manifest entries into memory without modifying or deleting any files on disk.
pub async fn fetch_specific_manifest_entries_to_memory(
    client: &Client,
    otc: &OtClientConfigJson,
    entries: &[RemoteFileEntry],
    cancel: Arc<AtomicBool>,
) -> Result<Vec<(String, Vec<u8>)>, String> {
    if entries.is_empty() {
        return Ok(Vec::new());
    }
    validate_remote_https_url(&otc.url)?;

    let cdn_url = resolve_redirect_url(client, &otc.url).await;
    let task_abort = AtomicBool::new(false);
    let mut fetched = Vec::with_capacity(entries.len());

    for entry in entries {
        if cancel.load(Ordering::Relaxed) {
            return Err("CANCELLED".to_string());
        }
        if entry.s == 0 {
            if !entry.h.eq_ignore_ascii_case(EMPTY_SHA256) {
                return Err(format!("Zły SHA-256 dla pustego pliku {}", entry.p));
            }
            fetched.push((entry.p.clone(), Vec::new()));
            continue;
        }
        if entry.c == 0 {
            return Err(format!("Nieprawidłowy rozmiar skompresowany dla {}", entry.p));
        }
        if entry.c > MAX_SINGLE_ENTRY_BYTES || entry.s > MAX_SINGLE_ENTRY_BYTES {
            return Err(format!(
                "Plik {} przekracza dopuszczalny limit rozmiaru ({} B)",
                entry.p, MAX_SINGLE_ENTRY_BYTES
            ));
        }

        let compressed = if entry.c > BATCH_MAX_SIZE_BYTES {
            let mut buf = Vec::with_capacity((entry.c as usize).min(MAX_VEC_PREALLOC_BYTES));
            let mut offset = 0u64;
            while offset < entry.c {
                let chunk_len = BATCH_MAX_SIZE_BYTES.min(entry.c - offset);
                let start = entry
                    .o
                    .checked_add(offset)
                    .ok_or_else(|| format!("Przepełnienie offsetu dla {}", entry.p))?;
                let end = start
                    .checked_add(chunk_len)
                    .and_then(|v| v.checked_sub(1))
                    .ok_or_else(|| format!("Przepełnienie zakresu dla {}", entry.p))?;
                let chunk = fetch_range_with_retry(
                    client,
                    &cdn_url,
                    &otc.url,
                    start,
                    end,
                    &cancel,
                    &task_abort,
                )
                .await?;
                buf.extend_from_slice(&chunk);
                offset += chunk_len;
            }
            buf
        } else {
            let end = entry
                .o
                .checked_add(entry.c)
                .and_then(|v| v.checked_sub(1))
                .ok_or_else(|| format!("Nieprawidłowy zakres HTTP Range dla {}", entry.p))?;
            fetch_range_with_retry(
                client,
                &cdn_url,
                &otc.url,
                entry.o,
                end,
                &cancel,
                &task_abort,
            )
            .await?
        };

        let raw = inflate_entry(&compressed, entry)?;
        fetched.push((entry.p.clone(), raw));
    }

    Ok(fetched)
}

/// Runs the full SHA-256 HTTP Range delta update for a server folder.
/// `confirmed_removals` to liczba usunięć, na którą użytkownik już się zgodził (0 = brak zgody).
pub async fn run_delta_update<P, L>(
    client: &Client,
    otc: &OtClientConfigJson,
    manifest: &FileManifestJson,
    dest_root: &Path,
    matcher: Arc<ProtectionMatcher>,
    cancel: Arc<AtomicBool>,
    confirmed_removals: usize,
    on_progress: P,
    on_log: L,
) -> Result<DeltaSyncStats, DeltaError>
where
    P: Fn(f64, u64, u64, f64, String) + Send + Sync + 'static,
    L: Fn(String) + Send + Sync + 'static,
{
    validate_remote_https_url(&otc.url)?;
    fs::create_dir_all(dest_root)
        .map_err(|e| format!("Błąd tworzenia folderu {}: {}", dest_root.display(), e))?;

    let dest_owned = dest_root.to_path_buf();
    let manifest_clone = manifest.clone();
    let matcher_clone = matcher.clone();
    let cancel_clone = cancel.clone();

    let (needed, protected_skipped) = tokio::task::spawn_blocking(move || {
        compute_needed_entries(&manifest_clone, &dest_owned, &matcher_clone, &cancel_clone)
    })
    .await
    .map_err(|e| format!("Błąd skanowania plików: {}", e))?;

    if cancel.load(Ordering::Relaxed) {
        return Err("CANCELLED".to_string().into());
    }

    let planned_removals = find_removable_extra_files(manifest, dest_root, &matcher);
    if planned_removals.len() > REMOVALS_WITHOUT_CONFIRMATION.max(confirmed_removals) {
        return Err(DeltaError::NeedsRemovalConfirmation {
            count: planned_removals.len(),
            sample: planned_removals
                .iter()
                .take(REMOVALS_SAMPLE_LEN)
                .map(|p| to_rel_display(p, dest_root))
                .collect(),
        });
    }

    if let Some(ref dirs) = manifest.empty_dirs {
        for d in dirs {
            if let Ok(dir_path) = join_safe_path(dest_root, d) {
                let _ = fs::create_dir_all(dir_path);
            }
        }
    }

    let mut empty_written = 0usize;
    let mut non_empty = Vec::new();
    for entry in &needed {
        if entry.s == 0 {
            if !entry.h.eq_ignore_ascii_case(EMPTY_SHA256) {
                return Err(format!("Zły SHA-256 dla pustego pliku {}", entry.p).into());
            }
            let target = join_safe_path(dest_root, &entry.p)?;
            atomic_write_file_windows(&target, &[])?;
            empty_written += 1;
        } else {
            non_empty.push(entry.clone());
        }
    }

    let mut total_downloaded_bytes = 0u64;
    let total_files = needed.len();

    if !non_empty.is_empty() {
        non_empty.sort_by_key(|e| e.o);
        let mut batches: Vec<RangeBatch> = Vec::new();
        let mut large_entries: Vec<RemoteFileEntry> = Vec::new();

        for e in non_empty {
            if e.c == 0 {
                return Err(format!("Nieprawidłowy rozmiar skompresowany (0 B) dla {}", e.p).into());
            }
            if e.c > BATCH_MAX_SIZE_BYTES {
                large_entries.push(e);
                continue;
            }
            let e_end = e
                .o
                .checked_add(e.c)
                .and_then(|v| v.checked_sub(1))
                .ok_or_else(|| format!("Nieprawidłowy offset/rozmiar dla {}", e.p))?;
            if let Some(last) = batches.last_mut() {
                let can_merge = e.o >= last.end
                    && e.o.saturating_sub(last.end) <= BATCH_MAX_GAP_BYTES
                    && e_end
                        .checked_sub(last.start)
                        .and_then(|d| d.checked_add(1))
                        .map(|span| span <= BATCH_MAX_SIZE_BYTES)
                        .unwrap_or(false);
                if can_merge {
                    last.end = last.end.max(e_end);
                    last.entries.push(e);
                    continue;
                }
            }
            batches.push(RangeBatch {
                start: e.o,
                end: e_end,
                entries: vec![e],
            });
        }

        let batch_bytes: u64 = batches
            .iter()
            .fold(0u64, |acc, b| acc.saturating_add(b.end.saturating_sub(b.start).saturating_add(1)));
        let large_bytes: u64 = large_entries
            .iter()
            .fold(0u64, |acc, e| acc.saturating_add(e.c));
        let total_download_bytes = batch_bytes.saturating_add(large_bytes);
        total_downloaded_bytes = total_download_bytes;

        on_log(format!(
            "Zoptymalizowano do {} zapytań HTTP Range ({} plików, chronionych pominięto: {}).",
            batches.len() + large_entries.len(),
            total_files,
            protected_skipped
        ));

        on_progress(
            0.0,
            0,
            total_download_bytes,
            0.0,
            "Łączenie z serwerem plików...".to_string(),
        );

        let cdn_url = resolve_redirect_url(client, &otc.url).await;
        if cancel.load(Ordering::Relaxed) {
            return Err("CANCELLED".to_string().into());
        }

        let downloaded_acc = Arc::new(AtomicU64::new(0));
        let written_acc = Arc::new(AtomicUsize::new(empty_written));
        let started_at = Instant::now();
        let progress_cb = Arc::new(on_progress);
        let sem = Arc::new(Semaphore::new(MAX_CONCURRENT_DOWNLOADS));
        let task_abort = Arc::new(AtomicBool::new(false));

        // Serialized, strictly monotonic progress gate (45ms throttle) so concurrent
        // download/extract tasks never emit stale or out-of-order percentages.
        struct DeltaProgressGate {
            max_frac: f64,
            max_bytes: u64,
            last_emit: Instant,
            emitted_any: bool,
        }
        let progress_gate = Arc::new(Mutex::new(DeltaProgressGate {
            max_frac: 0.0,
            max_bytes: 0,
            last_emit: Instant::now(),
            emitted_any: false,
        }));

        let emit_delta_progress = {
            let dl_acc = downloaded_acc.clone();
            let wr_acc = written_acc.clone();
            let cb = progress_cb.clone();
            let gate = progress_gate.clone();
            Arc::new(move |force: bool| {
                let Ok(mut g) = gate.lock() else {
                    return;
                };
                let cur_bytes = dl_acc.load(Ordering::Relaxed).min(total_download_bytes);
                let cur_written = wr_acc.load(Ordering::Relaxed).min(total_files);
                let dl_frac = if total_download_bytes > 0 {
                    (cur_bytes as f64 / total_download_bytes as f64).clamp(0.0, 1.0)
                } else {
                    1.0
                };
                let wr_frac = if total_files > 0 {
                    (cur_written as f64 / total_files as f64).clamp(0.0, 1.0)
                } else {
                    1.0
                };
                // Smooth 88% network streaming + 12% disk decompression/write blend.
                let raw_frac = if force && cur_written >= total_files {
                    1.0
                } else {
                    (dl_frac * 0.88 + wr_frac * 0.12).clamp(0.0, 1.0)
                };
                let frac = raw_frac.max(g.max_frac);
                let bytes = cur_bytes.max(g.max_bytes).min(total_download_bytes);
                let now = Instant::now();
                if !force
                    && g.emitted_any
                    && frac < 1.0
                    && now.duration_since(g.last_emit) < Duration::from_millis(45)
                {
                    return;
                }
                g.max_frac = frac;
                g.max_bytes = bytes;
                g.last_emit = now;
                g.emitted_any = true;

                let elapsed = started_at.elapsed().as_secs_f64().max(0.05);
                let speed = (bytes as f64 / 1_048_576.0) / elapsed;
                cb(
                    frac,
                    bytes,
                    total_download_bytes,
                    speed,
                    format!("Delta: ({}/{})", cur_written, total_files),
                );
            })
        };

        let mut handles = Vec::new();

        for batch in batches {
            if cancel.load(Ordering::Relaxed) || task_abort.load(Ordering::Relaxed) {
                break;
            }
            let permit = sem
                .clone()
                .acquire_owned()
                .await
                .map_err(|_| "Błąd semafora pobierania".to_string())?;
            if cancel.load(Ordering::Relaxed) || task_abort.load(Ordering::Relaxed) {
                drop(permit);
                break;
            }
            let client_c = client.clone();
            let cdn_c = cdn_url.clone();
            let zip_c = otc.url.clone();
            let dest_c = dest_root.to_path_buf();
            let cancel_c = cancel.clone();
            let abort_c = task_abort.clone();
            let dl_acc = downloaded_acc.clone();
            let wr_acc = written_acc.clone();
            let emit_c = emit_delta_progress.clone();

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
                    let batch_data = fetch_range_streaming(
                        &client_c,
                        &cdn_c,
                        &zip_c,
                        batch.start,
                        batch.end,
                        &cancel_c,
                        &abort_c,
                        &on_chunk,
                    )
                    .await?;

                    for entry in batch.entries {
                        if cancel_c.load(Ordering::Relaxed) {
                            return Err("CANCELLED".to_string());
                        }
                        if abort_c.load(Ordering::Relaxed) {
                            return Err("ABORTED".to_string());
                        }
                        let rel_start = entry
                            .o
                            .checked_sub(batch.start)
                            .ok_or_else(|| format!("Błędny offset w paczce dla {}", entry.p))?
                            as usize;
                        let rel_end = rel_start
                            .checked_add(entry.c as usize)
                            .ok_or_else(|| format!("Przepełnienie zakresu dla {}", entry.p))?;
                        if rel_end > batch_data.len() {
                            return Err(format!("Błędny offset w paczce dla {}", entry.p));
                        }
                        let slice = &batch_data[rel_start..rel_end];
                        let raw = inflate_entry(slice, &entry)?;
                        let target = join_safe_path(&dest_c, &entry.p)?;
                        atomic_write_file_windows(&target, &raw)?;
                        wr_acc.fetch_add(1, Ordering::Relaxed);
                        emit_c(false);
                    }
                    Ok(())
                }
                .await;

                if res.is_err() {
                    abort_c.store(true, Ordering::SeqCst);
                }
                res
            }));
        }

        for large in large_entries {
            if cancel.load(Ordering::Relaxed) || task_abort.load(Ordering::Relaxed) {
                break;
            }
            let permit = sem
                .clone()
                .acquire_owned()
                .await
                .map_err(|_| "Błąd semafora pobierania".to_string())?;
            if cancel.load(Ordering::Relaxed) || task_abort.load(Ordering::Relaxed) {
                drop(permit);
                break;
            }
            let client_c = client.clone();
            let cdn_c = cdn_url.clone();
            let zip_c = otc.url.clone();
            let dest_c = dest_root.to_path_buf();
            let cancel_c = cancel.clone();
            let abort_c = task_abort.clone();
            let dl_acc = downloaded_acc.clone();
            let wr_acc = written_acc.clone();
            let emit_c = emit_delta_progress.clone();

            handles.push(tokio::spawn(async move {
                let _permit = permit;
                let res: Result<(), String> = async {
                    if cancel_c.load(Ordering::Relaxed) {
                        return Err("CANCELLED".to_string());
                    }
                    if abort_c.load(Ordering::Relaxed) {
                        return Err("ABORTED".to_string());
                    }
                    let cb_inner = |_cur_b: u64, _: usize| {
                        emit_c(false);
                    };
                    download_large_entry(
                        &client_c,
                        &cdn_c,
                        &zip_c,
                        &large,
                        &dest_c,
                        &cancel_c,
                        &abort_c,
                        &dl_acc,
                        &cb_inner,
                    )
                    .await?;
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
                    first_err = Some(format!("Błąd wątku pobierania: {}", e));
                    for rem in iter {
                        rem.abort();
                        let _ = rem.await;
                    }
                    break;
                }
            }
        }
        if let Some(err) = first_err {
            return Err(err.into());
        }
        if saw_aborted {
            if cancel.load(Ordering::Relaxed) {
                return Err("CANCELLED".to_string().into());
            }
            return Err("Pobieranie przerwane z powodu błędu równoległego zadania.".to_string().into());
        }
        emit_delta_progress(true);
    }

    if cancel.load(Ordering::Relaxed) {
        return Err("CANCELLED".to_string().into());
    }

    // Remove stale files absent from manifest unless protected by do_not_delete / do_not_modify
    let extra_files = find_removable_extra_files(manifest, dest_root, &matcher);
    let mut removed_names = Vec::new();
    for path in extra_files {
        if fs::remove_file(&path).is_ok() {
            removed_names.push(to_rel_display(&path, dest_root));
        }
    }
    let removed_files = removed_names.len();
    if removed_files > 0 {
        let shown = removed_files.min(MAX_REMOVED_NAMES_IN_LOG);
        let rest = if removed_files > shown {
            format!(" … i {} więcej", removed_files - shown)
        } else {
            String::new()
        };
        on_log(format!(
            "Usunięto pliki spoza listy serwera ({}): {}{}",
            removed_files,
            removed_names[..shown].join(", "),
            rest
        ));
    }

    Ok(DeltaSyncStats {
        written_files: total_files,
        removed_files,
        skipped_protected: protected_skipped,
        downloaded_bytes: total_downloaded_bytes,
    })
}

/// Full `.zip` fallback when `.files.gz` is absent or HTTP Range is unavailable.
/// Streams the archive directly to a temporary file on disk (avoiding ~600 MB RAM spikes),
/// reports live progress + supports cancellation, verifies SHA-256, and respects `do_not_modify`.
pub async fn run_full_zip_fallback<P>(
    client: &Client,
    otc: &OtClientConfigJson,
    dest_root: &Path,
    matcher: Arc<ProtectionMatcher>,
    cancel: Arc<AtomicBool>,
    on_progress: P,
) -> Result<DeltaSyncStats, String>
where
    P: Fn(f64, u64, u64, f64, String) + Send + Sync + 'static,
{
    validate_remote_https_url(&otc.url)?;
    fs::create_dir_all(dest_root)
        .map_err(|e| format!("Błąd tworzenia folderu {}: {}", dest_root.display(), e))?;

    on_progress(0.0, 0, 0, 0.0, "Pobieranie pełnej paczki ZIP...".to_string());
    let mut resp = client
        .get(&otc.url)
        .header(USER_AGENT, launcher_user_agent())
        .send()
        .await
        .map_err(|e| format!("Błąd pobierania pełnej paczki ZIP: {}", e))?;

    if !resp.status().is_success() {
        return Err(format!("HTTP {} dla pełnej paczki ZIP", resp.status()));
    }

    let expected_total = resp.content_length().unwrap_or(0);
    if expected_total > MAX_FULL_ZIP_BYTES {
        return Err("Pełna paczka ZIP przekracza dopuszczalny limit rozmiaru.".to_string());
    }

    let zip_tmp = std::env::temp_dir().join(format!("xxxots_full_update_{}.zip.tmp", Uuid::new_v4()));
    let mut out_file = File::create(&zip_tmp)
        .map_err(|e| format!("Nie można utworzyć tymczasowego pliku ZIP: {}", e))?;

    let mut hasher = Sha256::new();
    let mut downloaded: u64 = 0;
    let started_at = Instant::now();
    let mut last_emit = Instant::now();
    let mut emitted_any = false;
    let mut max_frac = 0.0f64;

    while let Some(chunk) = resp
        .chunk()
        .await
        .map_err(|e| {
            let _ = fs::remove_file(&zip_tmp);
            format!("Błąd odczytu paczki ZIP: {}", e)
        })?
    {
        if cancel.load(Ordering::Relaxed) {
            drop(out_file);
            let _ = fs::remove_file(&zip_tmp);
            return Err("CANCELLED".to_string());
        }
        downloaded = downloaded.saturating_add(chunk.len() as u64);
        if downloaded > MAX_FULL_ZIP_BYTES {
            drop(out_file);
            let _ = fs::remove_file(&zip_tmp);
            return Err("Pobierana paczka ZIP przekroczyła dopuszczalny limit rozmiaru.".to_string());
        }
        if let Err(e) = out_file.write_all(&chunk) {
            drop(out_file);
            let _ = fs::remove_file(&zip_tmp);
            return Err(format!("Błąd zapisu tymczasowej paczki ZIP: {}", e));
        }
        hasher.update(&chunk);

        let now = Instant::now();
        if emitted_any && now.duration_since(last_emit) < Duration::from_millis(45) {
            continue;
        }
        last_emit = now;
        emitted_any = true;

        let elapsed = started_at.elapsed().as_secs_f64().max(0.05);
        let speed = (downloaded as f64 / 1_048_576.0) / elapsed;
        let tot = expected_total.max(downloaded);
        let frac = if tot > 0 {
            ((downloaded as f64 / tot as f64).clamp(0.0, 1.0) * 0.85).max(max_frac)
        } else {
            0.40f64.max(max_frac)
        };
        max_frac = frac;
        on_progress(
            frac,
            downloaded,
            tot,
            speed,
            "Pobieranie pełnej paczki ZIP...".to_string(),
        );
    }

    if let Err(e) = out_file.flush() {
        drop(out_file);
        let _ = fs::remove_file(&zip_tmp);
        return Err(format!("Błąd opróżniania bufora pliku ZIP: {}", e));
    }
    drop(out_file);

    if cancel.load(Ordering::Relaxed) {
        let _ = fs::remove_file(&zip_tmp);
        return Err("CANCELLED".to_string());
    }

    let total_bytes = downloaded;
    on_progress(
        0.90,
        total_bytes,
        total_bytes,
        0.0,
        "Weryfikacja SHA-256 i rozpakowywanie...".to_string(),
    );

    if !otc.sha256.is_empty() {
        let actual = hex::encode(hasher.finalize());
        if !actual.eq_ignore_ascii_case(&otc.sha256) {
            let _ = fs::remove_file(&zip_tmp);
            return Err("Pobrana paczka ZIP jest uszkodzona (zły SHA-256).".to_string());
        }
    }

    let dest_owned = dest_root.to_path_buf();
    let cancel_c = cancel.clone();
    let zip_tmp_extract = zip_tmp.clone();

    let extract_res = tokio::task::spawn_blocking(move || -> Result<(usize, usize), String> {
        let zip_file = File::open(&zip_tmp_extract)
            .map_err(|e| format!("Nie można otworzyć pobranego ZIP: {}", e))?;
        let mut archive =
            zip::ZipArchive::new(zip_file).map_err(|e| format!("Błąd otwierania ZIP: {}", e))?;

        let mut written_files = 0usize;
        let mut skipped_protected = 0usize;

        for i in 0..archive.len() {
            if cancel_c.load(Ordering::Relaxed) {
                return Err("CANCELLED".to_string());
            }
            let file = archive
                .by_index(i)
                .map_err(|e| format!("Błąd wpisu ZIP #{}: {}", i, e))?;
            let Some(rel) = sanitize_relative_path(file.name()) else {
                continue;
            };
            let target = join_safe_path(&dest_owned, &rel)?;

            if file.is_dir() {
                let _ = fs::create_dir_all(&target);
                continue;
            }

            if matcher.should_skip_modify(&rel, target.is_file()) {
                skipped_protected += 1;
                continue;
            }

            let entry_size = file.size();
            if entry_size > MAX_SINGLE_ENTRY_BYTES {
                return Err(format!(
                    "Wpis {} w archiwum ZIP przekracza limit rozmiaru ({} B)",
                    rel, MAX_SINGLE_ENTRY_BYTES
                ));
            }

            let mut buf = Vec::with_capacity((entry_size as usize).min(MAX_VEC_PREALLOC_BYTES));
            file.take(MAX_SINGLE_ENTRY_BYTES.saturating_add(1))
                .read_to_end(&mut buf)
                .map_err(|e| format!("Błąd odczytu {} z ZIP: {}", rel, e))?;
            if buf.len() as u64 > MAX_SINGLE_ENTRY_BYTES {
                return Err(format!(
                    "Rozpakowany plik {} przekracza limit rozmiaru ({} B)",
                    rel, MAX_SINGLE_ENTRY_BYTES
                ));
            }
            atomic_write_file_windows(&target, &buf)?;
            written_files += 1;
        }

        Ok((written_files, skipped_protected))
    })
    .await;

    let _ = fs::remove_file(&zip_tmp);

    let (written, skipped) =
        extract_res.map_err(|e| format!("Błąd rozpakowywania ZIP: {}", e))??;

    Ok(DeltaSyncStats {
        written_files: written,
        removed_files: 0,
        skipped_protected: skipped,
        downloaded_bytes: total_bytes,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::ProtectionRuleSet;

    fn manifest(paths: &[&str]) -> FileManifestJson {
        FileManifestJson {
            format: None,
            zip_sha256: None,
            zip_size: None,
            empty_dirs: None,
            files: paths
                .iter()
                .map(|p| RemoteFileEntry {
                    p: p.to_string(),
                    s: 0,
                    h: EMPTY_SHA256.to_string(),
                    o: 0,
                    c: 0,
                    m: 0,
                })
                .collect(),
        }
    }

    #[test]
    fn rejects_empty_or_truncated_manifest() {
        assert!(validate_manifest_completeness(&manifest(&[])).is_err());
        assert!(validate_manifest_completeness(&manifest(&["init.lua", "data/a.png"])).is_err());
        assert!(validate_manifest_completeness(&manifest(&["init.lua", "media/Media.exe"])).is_err());
        assert!(validate_manifest_completeness(&manifest(&["XXXOTS-OTClient.exe"])).is_err());
        assert!(
            validate_manifest_completeness(&manifest(&["init.lua", "XXXOTS-OTClient.exe"])).is_ok()
        );
    }

    #[tokio::test]
    async fn mass_removal_needs_confirmation_and_is_logged() {
        let root = std::env::temp_dir().join(format!("xxxots_upd_{}", Uuid::new_v4()));
        fs::create_dir_all(root.join("modules")).unwrap();
        for name in ["init.lua", "XXXOTS-OTClient.exe"] {
            fs::write(root.join(name), b"").unwrap();
        }
        let extra = REMOVALS_WITHOUT_CONFIRMATION + 1;
        for i in 0..extra {
            fs::write(root.join("modules").join(format!("{i}.lua")), b"x").unwrap();
        }
        let otc = OtClientConfigJson {
            version: "1".into(),
            url: "https://example.invalid/client.zip".into(),
            sha256: String::new(),
            files_url: None,
            files_sha256: None,
            executable: None,
            folder: None,
            size_mb: None,
        };
        let man = manifest(&["init.lua", "XXXOTS-OTClient.exe"]);
        let matcher =
            Arc::new(ProtectionMatcher::compile(&ProtectionRuleSet::default()).unwrap());
        let logs = Arc::new(Mutex::new(Vec::<String>::new()));

        for confirmed in [0, extra] {
            let logs_c = logs.clone();
            let res = run_delta_update(
                &Client::new(),
                &otc,
                &man,
                &root,
                matcher.clone(),
                Arc::new(AtomicBool::new(false)),
                confirmed,
                |_, _, _, _, _| {},
                move |msg| logs_c.lock().unwrap().push(msg),
            )
            .await;
            let left = fs::read_dir(root.join("modules")).unwrap().count();
            if confirmed == 0 {
                assert!(matches!(
                    res,
                    Err(DeltaError::NeedsRemovalConfirmation { count, .. }) if count == extra
                ));
                assert_eq!(left, extra);
            } else {
                assert_eq!(res.unwrap().removed_files, extra);
                assert_eq!(left, 0);
            }
        }
        assert!(logs.lock().unwrap().iter().any(|l| l.contains("modules/")));
        let _ = fs::remove_dir_all(&root);
    }
}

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
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::Semaphore;
use uuid::Uuid;
use walkdir::WalkDir;

pub const LAUNCHER_USER_AGENT: &str = concat!("XXXOTS-Windows-Launcher/", env!("CARGO_PKG_VERSION"));
const EMPTY_SHA256: &str = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855";
const BATCH_MAX_GAP_BYTES: u64 = 65_536;
const BATCH_MAX_SIZE_BYTES: u64 = 8_388_608;
const MAX_CONCURRENT_DOWNLOADS: usize = 6;
const MAX_GUNZIP_SIZE: usize = 268_435_456;
const MAX_REL_PATH_LEN: usize = 1024;
const MOVE_RETRY_ATTEMPTS: usize = 8;
const MOVE_RETRY_DELAY_MS: u64 = 250;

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
        .user_agent(LAUNCHER_USER_AGENT)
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

pub async fn fetch_launcher_config(
    client: &Client,
    url: &str,
) -> Result<OtClientConfigJson, String> {
    let resp = client
        .get(url)
        .header("Cache-Control", "no-cache")
        .send()
        .await
        .map_err(|e| format!("Błąd pobierania launcher.json: {}", e))?;

    if !resp.status().is_success() {
        return Err(format!("HTTP {} dla launcher.json", resp.status()));
    }

    let bytes = resp
        .bytes()
        .await
        .map_err(|e| format!("Błąd odczytu launcher.json: {}", e))?;

    let cfg: LauncherConfigJson = serde_json::from_slice(&bytes)
        .map_err(|e| format!("Błąd parsowania launcher.json: {}", e))?;

    Ok(cfg.otclient)
}

pub async fn fetch_gzip_manifest(
    client: &Client,
    url: &str,
    expected_sha256: Option<&str>,
) -> Result<FileManifestJson, String> {
    let resp = client
        .get(url)
        .header("Cache-Control", "no-cache")
        .send()
        .await
        .map_err(|e| format!("Błąd pobierania .files.gz: {}", e))?;

    if !resp.status().is_success() {
        return Err(format!("HTTP {} dla .files.gz", resp.status()));
    }

    let gz_bytes = resp
        .bytes()
        .await
        .map_err(|e| format!("Błąd odczytu .files.gz: {}", e))?;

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

    if let Some(dirs) = manifest.empty_dirs {
        manifest.empty_dirs = Some(
            dirs.into_iter()
                .filter_map(|d| sanitize_relative_path(&d))
                .collect(),
        );
    }

    Ok(manifest)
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
        .header(USER_AGENT, LAUNCHER_USER_AGENT)
        .header(RANGE, "bytes=0-0")
        .send()
        .await;

    match resp {
        Ok(r) => r.url().to_string(),
        Err(_) => zip_url.to_string(),
    }
}

async fn fetch_range_with_retry(
    client: &Client,
    cdn_url: &str,
    zip_url: &str,
    start: u64,
    end: u64,
    cancel: &AtomicBool,
) -> Result<Vec<u8>, String> {
    let expected_len = (end - start + 1) as usize;
    let range_header = format!("bytes={}-{}", start, end);
    let mut current_url = cdn_url.to_string();
    let mut re_resolved = false;
    let backoffs = [600u64, 1800u64, 3000u64];

    for attempt in 0..=backoffs.len() {
        if cancel.load(Ordering::Relaxed) {
            return Err("CANCELLED".to_string());
        }

        let res = client
            .get(&current_url)
            .header(USER_AGENT, LAUNCHER_USER_AGENT)
            .header(RANGE, &range_header)
            .send()
            .await;

        match res {
            Ok(resp) => {
                let status = resp.status();
                if status.as_u16() == 206 {
                    let bytes = resp
                        .bytes()
                        .await
                        .map_err(|e| format!("Błąd odczytu fragmentu HTTP: {}", e))?;
                    if bytes.len() == expected_len {
                        return Ok(bytes.to_vec());
                    }
                    if attempt == backoffs.len() {
                        return Err(format!(
                            "Otrzymano {} B zamiast {} B",
                            bytes.len(),
                            expected_len
                        ));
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
            tokio::time::sleep(Duration::from_millis(backoffs[attempt])).await;
        }
    }

    Err("Nie udało się pobrać fragmentu paczki".to_string())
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

    for attempt in 1..=MOVE_RETRY_ATTEMPTS {
        if target.exists() {
            if let Ok(mut perms) = fs::metadata(target).map(|m| m.permissions()) {
                if perms.readonly() {
                    perms.set_readonly(false);
                    let _ = fs::set_permissions(target, perms);
                }
            }
            let _ = fs::remove_file(target);
        }

        match fs::rename(&tmp_path, target) {
            Ok(()) => return Ok(()),
            Err(e) if attempt < MOVE_RETRY_ATTEMPTS => {
                std::thread::sleep(Duration::from_millis(MOVE_RETRY_DELAY_MS));
                let _ = e;
            }
            Err(e) => {
                let _ = fs::remove_file(&tmp_path);
                return Err(format!(
                    "Nie można podmienić pliku {} (zamknij grę i spróbuj ponownie): {}",
                    file_name, e
                ));
            }
        }
    }

    let _ = fs::remove_file(&tmp_path);
    Err(format!("Nie można podmienić pliku {}", file_name))
}

fn inflate_entry(slice: &[u8], entry: &RemoteFileEntry) -> Result<Vec<u8>, String> {
    let raw = if entry.m == 0 {
        slice.to_vec()
    } else if entry.m == 8 {
        let mut decoder = DeflateDecoder::new(slice);
        let mut out = Vec::with_capacity(entry.s as usize);
        decoder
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
    downloaded_acc: &AtomicU64,
    on_progress: &F,
) -> Result<(), String>
where
    F: Fn(u64, usize) + Send + Sync,
{
    let target = join_safe_path(dest_root, &entry.p)?;
    let mut compressed = Vec::with_capacity(entry.c as usize);
    let mut offset = 0u64;

    while offset < entry.c {
        if cancel.load(Ordering::Relaxed) {
            return Err("CANCELLED".to_string());
        }
        let chunk_len = BATCH_MAX_SIZE_BYTES.min(entry.c - offset);
        let start = entry.o + offset;
        let end = start + chunk_len - 1;
        let chunk = fetch_range_with_retry(client, cdn_url, zip_url, start, end, cancel).await?;
        let new_total = downloaded_acc.fetch_add(chunk.len() as u64, Ordering::Relaxed)
            + chunk.len() as u64;
        on_progress(new_total, 0);
        compressed.extend_from_slice(&chunk);
        offset += chunk_len;
    }

    let raw = inflate_entry(&compressed, entry)?;
    atomic_write_file_windows(&target, &raw)?;
    Ok(())
}

/// Runs the full SHA-256 HTTP Range delta update for a server folder.
pub async fn run_delta_update<P, L>(
    client: &Client,
    otc: &OtClientConfigJson,
    manifest: &FileManifestJson,
    dest_root: &Path,
    matcher: Arc<ProtectionMatcher>,
    cancel: Arc<AtomicBool>,
    on_progress: P,
    on_log: L,
) -> Result<DeltaSyncStats, String>
where
    P: Fn(f64, u64, u64, f64, String) + Send + Sync + 'static,
    L: Fn(String) + Send + Sync + 'static,
{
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
        return Err("CANCELLED".to_string());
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
                return Err(format!("Zły SHA-256 dla pustego pliku {}", entry.p));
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
            if e.c > BATCH_MAX_SIZE_BYTES {
                large_entries.push(e);
                continue;
            }
            let e_end = e.o + e.c - 1;
            if let Some(last) = batches.last_mut() {
                if e.o >= last.end
                    && (e.o - last.end) <= BATCH_MAX_GAP_BYTES
                    && (e_end - last.start + 1) <= BATCH_MAX_SIZE_BYTES
                {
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

        let batch_bytes: u64 = batches.iter().map(|b| b.end - b.start + 1).sum();
        let large_bytes: u64 = large_entries.iter().map(|e| e.c).sum();
        let total_download_bytes = batch_bytes + large_bytes;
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
            return Err("CANCELLED".to_string());
        }

        let downloaded_acc = Arc::new(AtomicU64::new(0));
        let written_acc = Arc::new(AtomicUsize::new(empty_written));
        let started_at = Instant::now();
        let progress_cb = Arc::new(on_progress);
        let sem = Arc::new(Semaphore::new(MAX_CONCURRENT_DOWNLOADS));

        let mut handles = Vec::new();

        for batch in batches {
            let permit = sem
                .clone()
                .acquire_owned()
                .await
                .map_err(|_| "Błąd semafora pobierania".to_string())?;
            let client_c = client.clone();
            let cdn_c = cdn_url.clone();
            let zip_c = otc.url.clone();
            let dest_c = dest_root.to_path_buf();
            let cancel_c = cancel.clone();
            let dl_acc = downloaded_acc.clone();
            let wr_acc = written_acc.clone();
            let cb = progress_cb.clone();

            handles.push(tokio::spawn(async move {
                let _permit = permit;
                if cancel_c.load(Ordering::Relaxed) {
                    return Err("CANCELLED".to_string());
                }

                let batch_data = fetch_range_with_retry(
                    &client_c,
                    &cdn_c,
                    &zip_c,
                    batch.start,
                    batch.end,
                    &cancel_c,
                )
                .await?;

                let cur_bytes = dl_acc.fetch_add(batch_data.len() as u64, Ordering::Relaxed)
                    + batch_data.len() as u64;

                for entry in batch.entries {
                    if cancel_c.load(Ordering::Relaxed) {
                        return Err("CANCELLED".to_string());
                    }
                    let rel_start = (entry.o - batch.start) as usize;
                    let rel_end = rel_start + entry.c as usize;
                    if rel_end > batch_data.len() {
                        return Err(format!("Błędny offset w paczce dla {}", entry.p));
                    }
                    let slice = &batch_data[rel_start..rel_end];
                    let raw = inflate_entry(slice, &entry)?;
                    let target = join_safe_path(&dest_c, &entry.p)?;
                    atomic_write_file_windows(&target, &raw)?;
                    let cur_written = wr_acc.fetch_add(1, Ordering::Relaxed) + 1;

                    let elapsed = started_at.elapsed().as_secs_f64().max(0.05);
                    let speed = (cur_bytes as f64 / 1_048_576.0) / elapsed;
                    let frac = if total_download_bytes > 0 {
                        (cur_bytes as f64 / total_download_bytes as f64).clamp(0.0, 1.0)
                    } else {
                        1.0
                    };
                    cb(
                        frac,
                        cur_bytes.min(total_download_bytes),
                        total_download_bytes,
                        speed,
                        format!("Delta: ({}/{})", cur_written, total_files),
                    );
                }
                Ok::<(), String>(())
            }));
        }

        for large in large_entries {
            let permit = sem
                .clone()
                .acquire_owned()
                .await
                .map_err(|_| "Błąd semafora pobierania".to_string())?;
            let client_c = client.clone();
            let cdn_c = cdn_url.clone();
            let zip_c = otc.url.clone();
            let dest_c = dest_root.to_path_buf();
            let cancel_c = cancel.clone();
            let dl_acc = downloaded_acc.clone();
            let wr_acc = written_acc.clone();
            let cb = progress_cb.clone();

            handles.push(tokio::spawn(async move {
                let _permit = permit;
                let cb_inner = |cur_b: u64, _: usize| {
                    let elapsed = started_at.elapsed().as_secs_f64().max(0.05);
                    let speed = (cur_b as f64 / 1_048_576.0) / elapsed;
                    let frac = if total_download_bytes > 0 {
                        (cur_b as f64 / total_download_bytes as f64).clamp(0.0, 1.0)
                    } else {
                        1.0
                    };
                    let cur_w = wr_acc.load(Ordering::Relaxed);
                    cb(
                        frac,
                        cur_b.min(total_download_bytes),
                        total_download_bytes,
                        speed,
                        format!("Delta: ({}/{})", cur_w, total_files),
                    );
                };
                download_large_entry(
                    &client_c,
                    &cdn_c,
                    &zip_c,
                    &large,
                    &dest_c,
                    &cancel_c,
                    &dl_acc,
                    &cb_inner,
                )
                .await?;
                wr_acc.fetch_add(1, Ordering::Relaxed);
                Ok::<(), String>(())
            }));
        }

        for h in handles {
            match h.await {
                Ok(Ok(())) => {}
                Ok(Err(e)) => return Err(e),
                Err(e) => return Err(format!("Błąd wątku pobierania: {}", e)),
            }
        }
    }

    if cancel.load(Ordering::Relaxed) {
        return Err("CANCELLED".to_string());
    }

    // Remove stale files absent from manifest unless protected by do_not_delete / do_not_modify
    let extra_files = find_removable_extra_files(manifest, dest_root, &matcher);
    let mut removed_files = 0usize;
    for path in extra_files {
        if fs::remove_file(&path).is_ok() {
            removed_files += 1;
        }
    }

    Ok(DeltaSyncStats {
        written_files: total_files,
        removed_files,
        skipped_protected: protected_skipped,
        downloaded_bytes: total_downloaded_bytes,
    })
}

/// Full `.zip` fallback when `.files.gz` is absent or HTTP Range is unavailable.
/// Verifies archive SHA-256 and respects `do_not_modify` protection rules for existing player files.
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
    fs::create_dir_all(dest_root)
        .map_err(|e| format!("Błąd tworzenia folderu {}: {}", dest_root.display(), e))?;

    on_progress(0.0, 0, 0, 0.0, "Pobieranie pełnej paczki ZIP...".to_string());
    let resp = client
        .get(&otc.url)
        .header(USER_AGENT, LAUNCHER_USER_AGENT)
        .send()
        .await
        .map_err(|e| format!("Błąd pobierania pełnej paczki ZIP: {}", e))?;

    if !resp.status().is_success() {
        return Err(format!("HTTP {} dla pełnej paczki ZIP", resp.status()));
    }

    let zip_bytes = resp
        .bytes()
        .await
        .map_err(|e| format!("Błąd odczytu paczki ZIP: {}", e))?;

    if cancel.load(Ordering::Relaxed) {
        return Err("CANCELLED".to_string());
    }

    let total_bytes = zip_bytes.len() as u64;
    on_progress(
        0.92,
        0,
        0,
        0.0,
        "Weryfikacja SHA-256 i rozpakowywanie...".to_string(),
    );

    if !otc.sha256.is_empty() {
        let actual = sha256_bytes(&zip_bytes);
        if !actual.eq_ignore_ascii_case(&otc.sha256) {
            return Err("Pobrana paczka ZIP jest uszkodzona (zły SHA-256).".to_string());
        }
    }

    let dest_owned = dest_root.to_path_buf();
    let cancel_c = cancel.clone();
    let raw_zip = zip_bytes.to_vec();

    let (written, skipped) = tokio::task::spawn_blocking(move || -> Result<(usize, usize), String> {
        let cursor = io::Cursor::new(raw_zip);
        let mut archive =
            zip::ZipArchive::new(cursor).map_err(|e| format!("Błąd otwierania ZIP: {}", e))?;

        let mut written_files = 0usize;
        let mut skipped_protected = 0usize;

        for i in 0..archive.len() {
            if cancel_c.load(Ordering::Relaxed) {
                return Err("CANCELLED".to_string());
            }
            let mut file = archive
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

            let mut buf = Vec::with_capacity(file.size() as usize);
            file.read_to_end(&mut buf)
                .map_err(|e| format!("Błąd odczytu {} z ZIP: {}", rel, e))?;
            atomic_write_file_windows(&target, &buf)?;
            written_files += 1;
        }

        Ok((written_files, skipped_protected))
    })
    .await
    .map_err(|e| format!("Błąd rozpakowywania ZIP: {}", e))??;

    Ok(DeltaSyncStats {
        written_files: written,
        removed_files: 0,
        skipped_protected: skipped,
        downloaded_bytes: total_bytes,
    })
}


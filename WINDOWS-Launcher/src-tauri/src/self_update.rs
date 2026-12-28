use crate::models::{LauncherManifestJson, LauncherUpdateInfo, PROFILES};
use crate::updater::{launcher_user_agent, sha256_bytes, sha256_file};
use crate::windows_ops::is_dir_writable;
#[cfg(any(target_os = "windows", test))]
use crate::windows_ops::ps_single_quote;
use reqwest::header::USER_AGENT;
use reqwest::Client;
use sha2::{Digest, Sha256};
use std::cmp::Ordering;
use std::fs::{self, File};
use std::io::{Cursor, Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering as AtomicOrdering};
use std::sync::Arc;
use std::time::{Duration, Instant};

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;
#[cfg(target_os = "windows")]
use std::process::Command;
#[cfg(target_os = "windows")]
use uuid::Uuid;

pub const LAUNCHER_MANIFEST_URL: &str =
    "https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest/download/launcher-manifest.json";

const MAX_MANIFEST_BYTES: usize = 2 * 1024 * 1024;
const MAX_LAUNCHER_BINARY_BYTES: u64 = 128 * 1024 * 1024;
const ZSTD_PATCH_WINDOW_LOG: u32 = 27;
const STARTUP_CHECK_TIMEOUT_SECS: u64 = 5;
const MIN_STAGE_DURATION_MS: u64 = 350;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;
#[cfg(target_os = "windows")]
const DETACHED_PROCESS: u32 = 0x0000_0008;

#[derive(Debug, Clone)]
pub enum ManifestCheckOutcome {
    Offline,
    UpToDate,
    UpdateAvailable(LauncherUpdateInfo),
}

/// Compares SemVer strings (e.g. "1.1.0" vs "v1.2.0", ignoring leading "v" and "+build").
pub fn compare_semver(lhs: &str, rhs: &str) -> Ordering {
    fn parse(raw: &str) -> (Vec<u64>, Option<String>) {
        let trimmed = raw.trim().trim_start_matches(|c| c == 'v' || c == 'V');
        let without_build = trimmed.split('+').next().unwrap_or(trimmed);
        let mut parts = without_build.splitn(2, '-');
        let core = parts.next().unwrap_or("");
        let pre = parts.next().map(|s| s.to_string()).filter(|s| !s.is_empty());
        let nums: Vec<u64> = core
            .split('.')
            .map(|seg| seg.trim().parse::<u64>().unwrap_or(0))
            .collect();
        (nums, pre)
    }

    let (l_nums, l_pre) = parse(lhs);
    let (r_nums, r_pre) = parse(rhs);
    let max_len = l_nums.len().max(r_nums.len()).max(3);

    for i in 0..max_len {
        let lv = l_nums.get(i).copied().unwrap_or(0);
        let rv = r_nums.get(i).copied().unwrap_or(0);
        match lv.cmp(&rv) {
            Ordering::Equal => continue,
            ord => return ord,
        }
    }

    match (l_pre, r_pre) {
        (None, None) => Ordering::Equal,
        (None, Some(_)) => Ordering::Greater,
        (Some(_), None) => Ordering::Less,
        (Some(lp), Some(rp)) => lp.cmp(&rp),
    }
}

const ALLOWED_LAUNCHER_ASSET_PREFIXES: [&str; 1] =
    ["https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/"];

fn validate_https_url(raw: &str) -> Result<(), String> {
    let trimmed = raw.trim();
    if trimmed.is_empty()
        || trimmed.chars().any(|c| c.is_whitespace() || c.is_control())
        || trimmed.contains("..")
        || trimmed.contains('\\')
        || !ALLOWED_LAUNCHER_ASSET_PREFIXES
            .iter()
            .any(|prefix| trimmed.starts_with(prefix) && trimmed.len() > prefix.len())
    {
        return Err(format!("Niebezpieczny lub niedozwolony adres URL: {}", raw));
    }
    Ok(())
}

fn validate_sha256_hex(raw: &str) -> bool {
    raw.len() == 64 && raw.bytes().all(|b| b.is_ascii_hexdigit())
}

/// Fast 5-second connectivity check without touching `launcher-manifest.json`
/// (used when `auto_check_launcher_updates` is false or when manifest returns 404).
pub async fn check_connectivity_only(http: &Client) -> bool {
    let url = PROFILES[0].launcher_json_url;
    match http
        .get(url)
        .timeout(Duration::from_secs(STARTUP_CHECK_TIMEOUT_SECS))
        .header(USER_AGENT, launcher_user_agent())
        .header("Cache-Control", "no-cache")
        .send()
        .await
    {
        Ok(resp) => resp.status().as_u16() < 500,
        Err(_) => false,
    }
}

/// Checks `launcher-manifest.json` from GitHub Releases Latest with a short 5s timeout.
/// Distinguishes Offline (network/timeout error) from UpToDate and UpdateAvailable.
pub async fn check_for_launcher_update_status(
    http: &Client,
    current_version: &str,
    portable_root: &Path,
) -> Result<ManifestCheckOutcome, String> {
    let mut resp = match http
        .get(LAUNCHER_MANIFEST_URL)
        .timeout(Duration::from_secs(STARTUP_CHECK_TIMEOUT_SECS))
        .header(USER_AGENT, launcher_user_agent())
        .header("Cache-Control", "no-cache")
        .send()
        .await
    {
        Ok(r) => r,
        Err(_) => return Ok(ManifestCheckOutcome::Offline),
    };

    if resp.status().as_u16() == 404 {
        return if check_connectivity_only(http).await {
            Ok(ManifestCheckOutcome::UpToDate)
        } else {
            Ok(ManifestCheckOutcome::Offline)
        };
    }

    if !resp.status().is_success() {
        return Err(format!(
            "HTTP {} dla launcher-manifest.json",
            resp.status()
        ));
    }

    if let Some(len) = resp.content_length() {
        if len > MAX_MANIFEST_BYTES as u64 {
            return Err("Manifest launchera przekracza limit rozmiaru.".to_string());
        }
    }

    let mut bytes = Vec::with_capacity(
        resp.content_length()
            .unwrap_or(0)
            .min(MAX_MANIFEST_BYTES as u64) as usize,
    );
    loop {
        match resp.chunk().await {
            Ok(Some(chunk)) => {
                if bytes.len().saturating_add(chunk.len()) > MAX_MANIFEST_BYTES {
                    return Err("Manifest launchera przekracza limit rozmiaru.".to_string());
                }
                bytes.extend_from_slice(&chunk);
            }
            Ok(None) => break,
            Err(_) => return Ok(ManifestCheckOutcome::Offline),
        }
    }

    if bytes.is_empty() {
        return Err("Manifest launchera jest pusty.".to_string());
    }

    let manifest: LauncherManifestJson = serde_json::from_slice(&bytes)
        .map_err(|e| format!("Błąd parsowania launcher-manifest.json: {}", e))?;

    let Some(win) = manifest.windows else {
        return Ok(ManifestCheckOutcome::UpToDate);
    };

    let remote_version = win
        .version
        .as_deref()
        .or(manifest.version.as_deref())
        .unwrap_or("")
        .trim()
        .trim_start_matches(|c| c == 'v' || c == 'V')
        .to_string();
    if remote_version.is_empty() {
        return Ok(ManifestCheckOutcome::UpToDate);
    }

    if compare_semver(&remote_version, current_version) != Ordering::Greater {
        return Ok(ManifestCheckOutcome::UpToDate);
    }

    validate_https_url(&win.exe_url)?;
    if !validate_sha256_hex(&win.exe_sha256) {
        return Err("Nieprawidłowa suma exeSha256 w launcher-manifest.json.".to_string());
    }

    let current_exe = std::env::current_exe()
        .map_err(|e| format!("Nie można ustalić ścieżki bieżącego pliku .exe: {}", e))?;
    let exe_clone = current_exe.clone();
    let local_sha = tokio::task::spawn_blocking(move || sha256_file(&exe_clone))
        .await
        .map_err(|e| format!("Błąd wątku obliczania SHA-256: {}", e))?
        .map_err(|e| format!("Błąd odczytu bieżącego .exe: {}", e))?;

    // Loop prevention: if binary already has target SHA-256, never propose update again.
    if local_sha.eq_ignore_ascii_case(&win.exe_sha256) {
        return Ok(ManifestCheckOutcome::UpToDate);
    }

    let will_use_delta = win
        .patch_from_sha256
        .as_deref()
        .map(|s| s.eq_ignore_ascii_case(&local_sha))
        .unwrap_or(false)
        && win
            .patch_url
            .as_deref()
            .map(|u| validate_https_url(u).is_ok())
            .unwrap_or(false)
        && win
            .patch_sha256
            .as_deref()
            .map(validate_sha256_hex)
            .unwrap_or(false);

    let exe_size = win.exe_size.unwrap_or(0);
    let download_bytes = if will_use_delta {
        win.patch_size.or(win.exe_size).unwrap_or(0)
    } else {
        exe_size
    };

    let can_write = is_dir_writable(portable_root);

    Ok(ManifestCheckOutcome::UpdateAvailable(LauncherUpdateInfo {
        version: remote_version,
        current_version: current_version.to_string(),
        exe_url: win.exe_url,
        exe_sha256: win.exe_sha256,
        patch_from_sha256: win.patch_from_sha256,
        patch_url: win.patch_url,
        patch_sha256: win.patch_sha256,
        will_use_delta,
        can_write,
        download_bytes,
        exe_size,
        install_failed_before: false,
    }))
}

async fn ensure_min_stage_duration(stage_start: Instant) {
    let min_dur = Duration::from_millis(MIN_STAGE_DURATION_MS);
    let elapsed = stage_start.elapsed();
    if elapsed < min_dur {
        tokio::time::sleep(min_dur - elapsed).await;
    }
}

async fn download_to_vec_with_progress<F>(
    http: &Client,
    url: &str,
    max_bytes: u64,
    cancel: &Arc<AtomicBool>,
    on_chunk: F,
) -> Result<Vec<u8>, String>
where
    F: Fn(u64, Option<u64>, f64),
{
    if cancel.load(AtomicOrdering::SeqCst) {
        return Err("CANCELLED".to_string());
    }
    validate_https_url(url)?;
    let mut resp = http
        .get(url)
        .header(USER_AGENT, launcher_user_agent())
        .header("Cache-Control", "no-cache")
        .send()
        .await
        .map_err(|e| format!("Błąd pobierania {}: {}", url, e))?;

    if !resp.status().is_success() {
        return Err(format!("HTTP {} dla {}", resp.status(), url));
    }

    let total = resp.content_length();
    if let Some(len) = total {
        if len > max_bytes {
            return Err("Pobierany plik przekracza dopuszczalny limit rozmiaru.".to_string());
        }
    }

    let mut out = Vec::with_capacity(total.unwrap_or(0).min(16 * 1024 * 1024) as usize);
    let mut downloaded: u64 = 0;
    let started = Instant::now();

    while let Some(chunk) = resp
        .chunk()
        .await
        .map_err(|e| format!("Błąd strumienia HTTP: {}", e))?
    {
        if cancel.load(AtomicOrdering::SeqCst) {
            return Err("CANCELLED".to_string());
        }
        downloaded += chunk.len() as u64;
        if downloaded > max_bytes {
            return Err("Pobierany plik przekroczył limit rozmiaru.".to_string());
        }
        out.extend_from_slice(&chunk);
        let secs = started.elapsed().as_secs_f64().max(0.12);
        let mbps = (downloaded as f64 / 1_048_576.0) / secs;
        on_chunk(downloaded, total, mbps);
    }

    Ok(out)
}

async fn download_to_file_with_progress<F>(
    http: &Client,
    url: &str,
    target_path: &Path,
    max_bytes: u64,
    cancel: &Arc<AtomicBool>,
    on_chunk: F,
) -> Result<String, String>
where
    F: Fn(u64, Option<u64>, f64),
{
    if cancel.load(AtomicOrdering::SeqCst) {
        return Err("CANCELLED".to_string());
    }
    validate_https_url(url)?;
    let mut resp = http
        .get(url)
        .header(USER_AGENT, launcher_user_agent())
        .header("Cache-Control", "no-cache")
        .send()
        .await
        .map_err(|e| format!("Błąd pobierania {}: {}", url, e))?;

    if !resp.status().is_success() {
        return Err(format!("HTTP {} dla {}", resp.status(), url));
    }

    let total = resp.content_length();
    if let Some(len) = total {
        if len > max_bytes {
            return Err("Plik aktualizacji przekracza dopuszczalny limit rozmiaru.".to_string());
        }
    }

    let mut file = File::create(target_path)
        .map_err(|e| format!("Nie można utworzyć pliku tymczasowego: {}", e))?;
    let mut hasher = Sha256::new();
    let mut downloaded: u64 = 0;
    let started = Instant::now();

    while let Some(chunk) = resp
        .chunk()
        .await
        .map_err(|e| format!("Błąd strumienia HTTP: {}", e))?
    {
        if cancel.load(AtomicOrdering::SeqCst) {
            drop(file);
            let _ = fs::remove_file(target_path);
            return Err("CANCELLED".to_string());
        }
        downloaded += chunk.len() as u64;
        if downloaded > max_bytes {
            drop(file);
            let _ = fs::remove_file(target_path);
            return Err("Pobierany plik przekroczył limit rozmiaru.".to_string());
        }
        file.write_all(&chunk).map_err(|e| {
            let _ = fs::remove_file(target_path);
            format!("Błąd zapisu pliku .new: {}", e)
        })?;
        hasher.update(&chunk);
        let secs = started.elapsed().as_secs_f64().max(0.12);
        let mbps = (downloaded as f64 / 1_048_576.0) / secs;
        on_chunk(downloaded, total, mbps);
    }

    file.sync_all()
        .map_err(|e| format!("Błąd synchronizacji pliku .new na dysk: {}", e))?;

    Ok(hex::encode(hasher.finalize()))
}

/// Downloads and stages `XXXOTS-Launcher.exe.new` beside the running executable.
/// Attempts Zstd binary delta patching (`--patch-from` dictionary) first when local SHA matches `patchFromSha256`,
/// and transparently falls back to downloading the full `exeUrl` on any mismatch or patch error.
/// Strictly touches ONLY the launcher executable (`.new`), never game client folders or user configs.
pub async fn download_and_stage_windows_update<P, L>(
    http: &Client,
    info: &LauncherUpdateInfo,
    cancel: Arc<AtomicBool>,
    on_progress: P,
    on_log: L,
) -> Result<(PathBuf, PathBuf, bool), String>
where
    P: Fn(f64, u64, u64, f64, String, String) + Send + Sync,
    L: Fn(String) + Send + Sync,
{
    let current_exe = std::env::current_exe()
        .map_err(|e| format!("Nie można ustalić ścieżki launchera: {}", e))?;
    let exe_name = current_exe
        .file_name()
        .and_then(|n| n.to_str())
        .ok_or_else(|| "Nieprawidłowa nazwa pliku wykonywalnego launchera.".to_string())?;
    let new_exe = current_exe.with_file_name(format!("{}.new", exe_name));

    if new_exe.exists() {
        let _ = fs::remove_file(&new_exe);
    }

    if cancel.load(AtomicOrdering::SeqCst) {
        return Err("CANCELLED".to_string());
    }

    on_progress(
        0.04,
        0,
        info.download_bytes,
        0.0,
        "Pobieranie zmian...".to_string(),
        "downloading".to_string(),
    );

    let exe_hash_path = current_exe.clone();
    let local_sha = tokio::task::spawn_blocking(move || -> Result<String, String> {
        sha256_file(&exe_hash_path)
            .map_err(|e| format!("Nie można obliczyć sumy SHA-256 bieżącego pliku .exe: {}", e))
    })
    .await
    .map_err(|e| format!("Błąd wątku obliczania SHA-256 .exe: {}", e))??;

    if local_sha.eq_ignore_ascii_case(&info.exe_sha256) {
        return Err("ALREADY_UP_TO_DATE".to_string());
    }

    let can_try_delta = info
        .patch_from_sha256
        .as_deref()
        .map(|s| s.eq_ignore_ascii_case(&local_sha))
        .unwrap_or(false)
        && info.patch_url.as_deref().is_some()
        && info
            .patch_sha256
            .as_deref()
            .map(validate_sha256_hex)
            .unwrap_or(false);

    if can_try_delta {
        let patch_url = info.patch_url.as_deref().unwrap_or("");
        let expected_patch_sha = info.patch_sha256.as_deref().unwrap_or("");

        let delta_attempt: Result<(), String> = async {
            let patch_bytes = download_to_vec_with_progress(
                http,
                patch_url,
                MAX_LAUNCHER_BINARY_BYTES,
                &cancel,
                |done, total, mbps| {
                    let tot = total.unwrap_or(info.download_bytes).max(done);
                    let frac = if tot > 0 {
                        0.06 + 0.64 * (done as f64 / tot as f64).clamp(0.0, 1.0)
                    } else {
                        0.32
                    };
                    on_progress(
                        frac,
                        done,
                        tot,
                        mbps,
                        "Pobieranie zmian...".to_string(),
                        "downloading".to_string(),
                    );
                },
            )
            .await?;

            if cancel.load(AtomicOrdering::SeqCst) {
                return Err("CANCELLED".to_string());
            }

            let verify_start = Instant::now();
            on_progress(
                0.76,
                patch_bytes.len() as u64,
                patch_bytes.len() as u64,
                0.0,
                "Weryfikacja SHA-256...".to_string(),
                "verifying".to_string(),
            );
            let actual_patch_sha = sha256_bytes(&patch_bytes);
            ensure_min_stage_duration(verify_start).await;
            if !actual_patch_sha.eq_ignore_ascii_case(expected_patch_sha) {
                return Err("Niezgodna suma SHA-256 łatki .zstpatch.".to_string());
            }

            if cancel.load(AtomicOrdering::SeqCst) {
                return Err("CANCELLED".to_string());
            }

            let install_start = Instant::now();
            on_progress(
                0.88,
                0,
                0,
                0.0,
                "Instalowanie...".to_string(),
                "installing".to_string(),
            );

            let dict_exe_path = current_exe.clone();
            let target_path = new_exe.clone();
            let expected_exe_sha = info.exe_sha256.clone();
            let cancel_clone = cancel.clone();
            let _actual_exe_sha = tokio::task::spawn_blocking(move || -> Result<String, String> {
                let prev_exe_bytes = fs::read(&dict_exe_path)
                    .map_err(|e| format!("Nie można odczytać bieżącego pliku .exe do słownika delta: {}", e))?;
                let mut decoder = zstd::stream::read::Decoder::with_dictionary(
                    Cursor::new(patch_bytes),
                    &prev_exe_bytes,
                )
                .map_err(|e| format!("Błąd inicjalizacji dekodera Zstd: {}", e))?;
                decoder
                    .window_log_max(ZSTD_PATCH_WINDOW_LOG)
                    .map_err(|e| format!("Błąd okna słownika Zstd: {}", e))?;

                let mut out = File::create(&target_path)
                    .map_err(|e| format!("Nie można zapisać pliku .new: {}", e))?;
                let mut hasher = Sha256::new();
                let mut buf = vec![0u8; 256 * 1024];
                let mut total_written: u64 = 0;

                loop {
                    if cancel_clone.load(AtomicOrdering::SeqCst) {
                        drop(out);
                        let _ = fs::remove_file(&target_path);
                        return Err("CANCELLED".to_string());
                    }
                    let n = decoder
                        .read(&mut buf)
                        .map_err(|e| format!("Błąd dekompresji łatki Zstd: {}", e))?;
                    if n == 0 {
                        break;
                    }
                    total_written += n as u64;
                    if total_written > MAX_LAUNCHER_BINARY_BYTES {
                        drop(out);
                        let _ = fs::remove_file(&target_path);
                        return Err("Zrekonstruowany .exe przekracza limit rozmiaru.".to_string());
                    }
                    out.write_all(&buf[..n])
                        .map_err(|e| format!("Błąd zapisu .new: {}", e))?;
                    hasher.update(&buf[..n]);
                }

                out.sync_all()
                    .map_err(|e| format!("Błąd synchronizacji .new: {}", e))?;

                let computed = hex::encode(hasher.finalize());
                if !computed.eq_ignore_ascii_case(&expected_exe_sha) {
                    let _ = fs::remove_file(&target_path);
                    return Err("Zrekonstruowany .exe ma niezgodną sumę SHA-256.".to_string());
                }
                Ok(computed)
            })
            .await
            .map_err(|e| format!("Błąd wątku rekonstrukcji Zstd: {}", e))??;

            ensure_min_stage_duration(install_start).await;
            Ok(())
        }
        .await;

        match delta_attempt {
            Ok(()) => {
                return Ok((current_exe, new_exe, true));
            }
            Err(err) if err == "CANCELLED" => {
                let _ = fs::remove_file(&new_exe);
                return Err("CANCELLED".to_string());
            }
            Err(err) => {
                let _ = fs::remove_file(&new_exe);
                on_log(format!(
                    "[SelfUpdate] Łatka różnicowa .zstpatch nie powiodła się ({}) — pobieram pełny plik .exe...",
                    err
                ));
            }
        }
    }

    // Attempt 2: Full EXE fallback with SHA-256 verification
    let fallback_expected_bytes = if info.exe_size > 0 {
        info.exe_size
    } else {
        info.download_bytes
    };
    on_progress(
        0.10,
        0,
        fallback_expected_bytes,
        0.0,
        "Pobieranie zmian...".to_string(),
        "downloading".to_string(),
    );

    let actual_sha = download_to_file_with_progress(
        http,
        &info.exe_url,
        &new_exe,
        MAX_LAUNCHER_BINARY_BYTES,
        &cancel,
        |done, total, mbps| {
            let tot = total.unwrap_or(fallback_expected_bytes).max(done);
            let frac = if tot > 0 {
                0.10 + 0.64 * (done as f64 / tot as f64).clamp(0.0, 1.0)
            } else {
                0.45
            };
            on_progress(
                frac,
                done,
                tot,
                mbps,
                "Pobieranie zmian...".to_string(),
                "downloading".to_string(),
            );
        },
    )
    .await?;

    if cancel.load(AtomicOrdering::SeqCst) {
        let _ = fs::remove_file(&new_exe);
        return Err("CANCELLED".to_string());
    }

    let verify_start = Instant::now();
    on_progress(
        0.80,
        0,
        0,
        0.0,
        "Weryfikacja SHA-256...".to_string(),
        "verifying".to_string(),
    );
    ensure_min_stage_duration(verify_start).await;

    if !actual_sha.eq_ignore_ascii_case(&info.exe_sha256) {
        let _ = fs::remove_file(&new_exe);
        return Err("Pobrany plik XXXOTS-Launcher-PORTABLE.exe ma niezgodną sumę SHA-256.".to_string());
    }

    let install_start = Instant::now();
    on_progress(
        0.92,
        0,
        0,
        0.0,
        "Instalowanie...".to_string(),
        "installing".to_string(),
    );
    ensure_min_stage_duration(install_start).await;

    if cancel.load(AtomicOrdering::SeqCst) {
        let _ = fs::remove_file(&new_exe);
        return Err("CANCELLED".to_string());
    }

    Ok((current_exe, new_exe, false))
}

/// Skrypt podmiany launchera. Zasada: `.old` i `.new` wolno usunąć tylko wtedy, gdy docelowy
/// `.exe` istnieje, żeby po żadnym błędzie nie zostać bez launchera.
#[cfg(any(target_os = "windows", test))]
fn build_self_replace_script(
    old_pid: u32,
    current_exe: &Path,
    new_exe: &Path,
    old_exe: &Path,
    work_dir: &Path,
) -> String {
    let body = format!(
        r#"$ErrorActionPreference = 'Stop'
$oldPid = {old_pid}
$targetExe = {target_exe}
$newExe = {new_exe}
$oldExe = {old_exe}
$workDir = {work_dir}

for ($i = 0; $i -lt 150; $i++) {{
  if (-not (Get-Process -Id $oldPid -ErrorAction SilentlyContinue)) {{ break }}
  Start-Sleep -Milliseconds 200
}}
Start-Sleep -Milliseconds 250

function Restore-Target {{
  foreach ($source in @($oldExe, $newExe)) {{
    if (Test-Path -LiteralPath $targetExe) {{ return }}
    if (Test-Path -LiteralPath $source) {{
      Move-Item -LiteralPath $source -Destination $targetExe -Force -ErrorAction SilentlyContinue
    }}
  }}
}}

$swapped = $false
for ($attempt = 0; $attempt -lt 40; $attempt++) {{
  try {{
    if (Test-Path -LiteralPath $targetExe) {{
      if (Test-Path -LiteralPath $oldExe) {{
        Remove-Item -LiteralPath $oldExe -Force -ErrorAction SilentlyContinue
      }}
      Move-Item -LiteralPath $targetExe -Destination $oldExe -Force
    }}
    Move-Item -LiteralPath $newExe -Destination $targetExe -Force
    $swapped = $true
    break
  }} catch {{
    if ((Test-Path -LiteralPath $oldExe) -and (-not (Test-Path -LiteralPath $targetExe))) {{
      Move-Item -LiteralPath $oldExe -Destination $targetExe -Force -ErrorAction SilentlyContinue
    }}
    Start-Sleep -Milliseconds 250
  }}
}}

if (-not $swapped) {{ Restore-Target }}

if (Test-Path -LiteralPath $targetExe) {{
  Remove-Item -LiteralPath $oldExe -Force -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath $newExe -Force -ErrorAction SilentlyContinue
  Start-Process -FilePath $targetExe -WorkingDirectory $workDir
}}

Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
"#,
        old_pid = old_pid,
        target_exe = ps_single_quote(current_exe),
        new_exe = ps_single_quote(new_exe),
        old_exe = ps_single_quote(old_exe),
        work_dir = ps_single_quote(work_dir),
    );
    // Prefix UTF-8 BOM so Windows PowerShell 5.1 preserves Polish/Unicode paths reliably.
    format!("\u{FEFF}{}", body.replace("\r\n", "\n").replace('\n', "\r\n"))
}

/// Spawns a detached hidden PowerShell helper in `%TEMP%` that waits for this process PID to exit,
/// atomically swaps `current_exe` <-> `new_exe` with rollback on failure, relaunches the updated launcher,
/// and deletes itself.
pub fn spawn_windows_self_replace_and_relaunch(
    current_exe: &Path,
    new_exe: &Path,
) -> Result<(), String> {
    #[cfg(target_os = "windows")]
    {
        if !new_exe.is_file() {
            return Err("Brak przygotowanego pliku .new do podmiany.".to_string());
        }

        let work_dir = current_exe
            .parent()
            .ok_or_else(|| "Nie można ustalić folderu roboczego launchera.".to_string())?;
        let exe_name = current_exe
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("XXXOTS-Launcher.exe");
        let old_exe = current_exe.with_file_name(format!("{}.old", exe_name));
        let old_pid = std::process::id();

        let script_path =
            std::env::temp_dir().join(format!("xxxots_self_update_{}.ps1", Uuid::new_v4()));

        let ps_body = build_self_replace_script(old_pid, current_exe, new_exe, &old_exe, work_dir);

        fs::write(&script_path, ps_body.as_bytes())
            .map_err(|e| format!("Nie można zapisać skryptu podmiany w TEMP: {}", e))?;

        let mut cmd = Command::new("powershell.exe");
        cmd.args([
            "-NoProfile",
            "-NonInteractive",
            "-WindowStyle",
            "Hidden",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
        ]);
        cmd.arg(&script_path);
        cmd.current_dir(std::env::temp_dir());
        cmd.creation_flags(CREATE_NO_WINDOW | DETACHED_PROCESS);
        cmd.spawn()
            .map_err(|e| format!("Nie można uruchomić procesu podmiany launchera: {}", e))?;

        Ok(())
    }

    #[cfg(not(target_os = "windows"))]
    {
        let _ = (current_exe, new_exe);
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn semver_ordering_cases() {
        assert_eq!(compare_semver("1.2.0", "1.1.0"), Ordering::Greater);
        assert_eq!(compare_semver("v1.2.0", "1.1.9"), Ordering::Greater);
        assert_eq!(compare_semver("1.1.0", "v1.1.0"), Ordering::Equal);
        assert_eq!(compare_semver("1.1.0", "1.2.0"), Ordering::Less);
        assert_eq!(compare_semver("1.2.0", "1.2.0-rc.1"), Ordering::Greater);
        assert_eq!(compare_semver("1.2.0-beta.1", "1.2.0"), Ordering::Less);
    }

    #[test]
    fn url_and_sha_validation() {
        assert!(validate_https_url("https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest/download/XXXOTS-Launcher.exe").is_ok());
        assert!(validate_https_url("https://evil.example/XXXOTS-Launcher.exe").is_err());
        assert!(validate_https_url("https://github.com/attacker/xxxOTS-Launcher-unofficial/releases/download/v1.0.0/a.exe").is_err());
        assert!(validate_https_url("http://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/a.exe").is_err());
        assert!(validate_https_url("https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/a b.exe").is_err());
        assert!(validate_sha256_hex("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"));
        assert!(!validate_sha256_hex("short"));
    }

    #[test]
    fn self_replace_script_keeps_a_working_exe_on_failure() {
        let dir = Path::new("/Gry/Gracz’s");
        let script = build_self_replace_script(
            7,
            &dir.join("L.exe"),
            &dir.join("L.exe.new"),
            &dir.join("L.exe.old"),
            dir,
        );
        assert!(script.starts_with('\u{FEFF}'));
        assert!(script.contains("$oldPid = 7\r\n"));
        assert!(script.contains("Gracz’’s"));
        assert!(!script.contains("{{"));

        // Sprzątanie `.old`/`.new` na końcu odbywa się dopiero po sprawdzeniu docelowego pliku.
        let tail = &script[script.find("{ Restore-Target }").unwrap()..];
        let guard = tail.find("if (Test-Path -LiteralPath $targetExe)").unwrap();
        assert!(guard < tail.find("Remove-Item -LiteralPath $oldExe").unwrap());
        assert!(guard < tail.find("Remove-Item -LiteralPath $newExe").unwrap());
    }
}

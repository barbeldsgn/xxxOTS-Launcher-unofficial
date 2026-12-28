use crate::models::{PROFILES, RunningCounts};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use sysinfo::{Pid, ProcessRefreshKind, ProcessesToUpdate, System, UpdateKind};
use uuid::Uuid;

#[cfg(any(target_os = "windows", test))]
use sha2::{Digest, Sha256};

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;
#[cfg(target_os = "windows")]
const DETACHED_PROCESS: u32 = 0x0000_0008;

/// Exclusively XXXOTS-owned directory names under `%APPDATA%` / `%LOCALAPPDATA%`.
/// Never includes generic `"OTClient"` / `"otclient"` directories that may belong to other OTS servers.
const USER_DATA_DIR_NAMES: [&str; 5] = [
    "XXXOTS",
    "XXXOTS-OTClient",
    "XXXOTSULTRA-OTClient",
    "com.xxxots.launcher.win",
    "XXXOTS Launcher",
];

/// Portable root is strictly the folder containing the launcher `.exe` (e.g. `C:\Games\XXXOTS`).
pub fn resolve_portable_root() -> PathBuf {
    std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|dir| dir.to_path_buf()))
        .or_else(|| std::env::current_dir().ok())
        .unwrap_or_else(|| PathBuf::from("."))
}

pub fn is_dir_writable(dir: &Path) -> bool {
    let probe = dir.join(format!(".xxxots_write_probe_{}.tmp", Uuid::new_v4()));
    match fs::write(&probe, b"ok") {
        Ok(()) => {
            let _ = fs::remove_file(&probe);
            true
        }
        Err(_) => false,
    }
}

fn normalize_cmp_path(p: &Path) -> String {
    let s = p
        .canonicalize()
        .unwrap_or_else(|_| p.to_path_buf())
        .to_string_lossy()
        .to_string();
    s.trim_start_matches(r"\\?\").to_ascii_lowercase()
}

/// Zwraca tekst jako literał PowerShell. Podwajane są wszystkie znaki, które PowerShell uznaje
/// za pojedynczy cudzysłów (także typograficzne).
#[cfg(any(target_os = "windows", test))]
fn ps_single_quote_str(raw: &str) -> String {
    let mut out = String::from("'");
    for c in raw.trim_start_matches(r"\\?\").chars() {
        out.push(c);
        if matches!(c, '\'' | '\u{2018}' | '\u{2019}' | '\u{201A}' | '\u{201B}') {
            out.push(c);
        }
    }
    out.push('\'');
    out
}

#[cfg(any(target_os = "windows", test))]
pub(crate) fn ps_single_quote(path: &Path) -> String {
    ps_single_quote_str(&path.to_string_lossy())
}

#[cfg(any(target_os = "windows", test))]
fn portable_root_id(portable_root: &Path) -> String {
    let canonical = portable_root
        .canonicalize()
        .unwrap_or_else(|_| portable_root.to_path_buf());
    let norm = normalize_windows_style_path(&canonical.to_string_lossy());
    let mut hasher = Sha256::new();
    hasher.update(norm.as_bytes());
    hex::encode(hasher.finalize())[..16].to_string()
}

#[cfg(any(target_os = "windows", test))]
fn build_relaunch_watcher_mutex_name(portable_root: &Path) -> String {
    format!(r"Local\XXXOTS_RelaunchWatcher_{}", portable_root_id(portable_root))
}

/// Uchwyt trzymany do końca procesu; dopóki istnieje, druga kopia launchera z tego samego
/// folderu się nie uruchomi.
pub struct InstanceLock {
    _file: Option<fs::File>,
}

/// Zwraca `None`, gdy launcher z tego folderu już działa. Każdy inny problem z plikiem blokady
/// nie może zatrzymać programu, więc wtedy działamy bez niej.
pub fn acquire_instance_lock(portable_root: &Path) -> Option<InstanceLock> {
    #[cfg(target_os = "windows")]
    {
        use std::os::windows::fs::OpenOptionsExt;
        const ERROR_SHARING_VIOLATION: i32 = 32;

        let path = std::env::temp_dir()
            .join(format!("xxxots_launcher_{}.lock", portable_root_id(portable_root)));
        // Kilka prób, bo poprzedni proces może się jeszcze zamykać po aktualizacji.
        for attempt in 0..15 {
            if attempt > 0 {
                std::thread::sleep(std::time::Duration::from_millis(200));
            }
            match fs::OpenOptions::new()
                .write(true)
                .create(true)
                .truncate(false)
                .share_mode(0)
                .open(&path)
            {
                Ok(file) => return Some(InstanceLock { _file: Some(file) }),
                Err(e) if e.raw_os_error() == Some(ERROR_SHARING_VIOLATION) => continue,
                Err(_) => return Some(InstanceLock { _file: None }),
            }
        }
        None
    }

    #[cfg(not(target_os = "windows"))]
    {
        let _ = portable_root;
        Some(InstanceLock { _file: None })
    }
}

#[cfg(any(target_os = "windows", test))]
fn build_relaunch_watcher_script(
    portable_root: &Path,
    launcher_exe: &Path,
    client_exe_paths: &[PathBuf],
) -> String {
    let root_canonical = portable_root
        .canonicalize()
        .unwrap_or_else(|_| portable_root.to_path_buf());
    let launcher_canonical = launcher_exe
        .canonicalize()
        .unwrap_or_else(|_| launcher_exe.to_path_buf());
    let mutex_name = build_relaunch_watcher_mutex_name(&root_canonical);

    let targets_ps = client_exe_paths
        .iter()
        .map(|p| {
            let canonical = p.canonicalize().unwrap_or_else(|_| p.to_path_buf());
            let norm = canonical
                .to_string_lossy()
                .trim_start_matches(r"\\?\")
                .to_lowercase();
            ps_single_quote_str(&norm)
        })
        .collect::<Vec<_>>()
        .join(", ");

    format!(
        "\u{FEFF}$ErrorActionPreference = 'SilentlyContinue'\r\n\
$mutexName = {mutex}\r\n\
$createdNew = $false\r\n\
$mutex = $null\r\n\
try {{\r\n\
  $mutex = New-Object System.Threading.Mutex($true, $mutexName, [ref]$createdNew)\r\n\
  if (-not $createdNew) {{ exit 0 }}\r\n\
  $targets = @({targets})\r\n\
  $launcher = {launcher}\r\n\
  $root = {root}\r\n\
  Start-Sleep -Milliseconds 1200\r\n\
  while ($true) {{\r\n\
    $alive = $false\r\n\
    Get-CimInstance Win32_Process | ForEach-Object {{\r\n\
      if ($_.ExecutablePath -and ($targets -contains $_.ExecutablePath.ToLower())) {{ $alive = $true }}\r\n\
    }}\r\n\
    if (-not $alive) {{ break }}\r\n\
    Start-Sleep -Seconds 2\r\n\
  }}\r\n\
  if (Test-Path -LiteralPath $launcher) {{\r\n\
    Start-Process -FilePath $launcher -ArgumentList '--from-game-exit' -WorkingDirectory $root\r\n\
  }}\r\n\
}} finally {{\r\n\
  if ($mutex -ne $null) {{\r\n\
    if ($createdNew) {{ try {{ $mutex.ReleaseMutex() }} catch {{}} }}\r\n\
    try {{ $mutex.Dispose() }} catch {{}}\r\n\
  }}\r\n\
  Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue\r\n\
}}\r\n",
        mutex = ps_single_quote_str(&mutex_name),
        targets = targets_ps,
        launcher = ps_single_quote(&launcher_canonical),
        root = ps_single_quote(&root_canonical),
    )
}

/// Counts running Windows OTClient instances for both `long` and `ultra` by exact executable path,
/// classifying each running PID into modded (BarbelMods) vs clean (`XXXOTS_CLEAN=1`).
///
/// Performance & EDR safety: reuses a single `sysinfo::System`, polls only `exe` across all
/// processes, and reads `environ` exclusively for newly discovered PIDs matching our game `.exe`.
pub fn count_running_clients(
    sys: &mut System,
    portable_root: &Path,
    folder_overrides: &HashMap<String, String>,
    exe_overrides: &HashMap<String, String>,
    known_pid_clean_mode: &mut HashMap<u32, bool>,
) -> RunningCounts {
    let exe_only = ProcessRefreshKind::nothing().with_exe(UpdateKind::OnlyIfNotSet);
    sys.refresh_processes_specifics(ProcessesToUpdate::All, true, exe_only);

    let mut target_paths: HashMap<&'static str, String> = HashMap::new();
    for p in &PROFILES {
        let folder = folder_overrides
            .get(p.id)
            .map(String::as_str)
            .unwrap_or(p.default_folder_name);
        let exe = exe_overrides
            .get(p.id)
            .map(String::as_str)
            .unwrap_or(p.default_executable);
        let full = portable_root.join(folder).join(exe);
        target_paths.insert(p.id, normalize_cmp_path(&full));
    }

    let mut matched: Vec<(Pid, u32, &'static str)> = Vec::new();
    let mut pids_needing_env: Vec<Pid> = Vec::new();
    let mut active_pids: HashSet<u32> = HashSet::new();

    for (&pid, proc) in sys.processes() {
        let pid_u32 = pid.as_u32();
        if let Some(exe_path) = proc.exe() {
            let norm = normalize_cmp_path(exe_path);
            let matched_server = if target_paths.get("long").map(|t| *t == norm).unwrap_or(false) {
                Some("long")
            } else if target_paths.get("ultra").map(|t| *t == norm).unwrap_or(false) {
                Some("ultra")
            } else {
                None
            };

            if let Some(server_id) = matched_server {
                active_pids.insert(pid_u32);
                matched.push((pid, pid_u32, server_id));
                if !known_pid_clean_mode.contains_key(&pid_u32) {
                    pids_needing_env.push(pid);
                }
            }
        }
    }

    if !pids_needing_env.is_empty() {
        let env_only = ProcessRefreshKind::nothing().with_environ(UpdateKind::OnlyIfNotSet);
        sys.refresh_processes_specifics(ProcessesToUpdate::Some(&pids_needing_env), false, env_only);

        for pid in pids_needing_env {
            let pid_u32 = pid.as_u32();
            let detected_clean = sys
                .process(pid)
                .map(|proc| {
                    proc.environ()
                        .iter()
                        .any(|kv| kv.to_string_lossy().eq_ignore_ascii_case("XXXOTS_CLEAN=1"))
                })
                .unwrap_or(false);
            known_pid_clean_mode.insert(pid_u32, detected_clean);
        }
    }

    let mut counts = RunningCounts::default();
    for (_, pid_u32, server_id) in matched {
        let is_clean = known_pid_clean_mode.get(&pid_u32).copied().unwrap_or(false);
        let breakdown = if server_id == "ultra" {
            &mut counts.ultra_breakdown
        } else {
            &mut counts.long_breakdown
        };
        if is_clean {
            breakdown.clean += 1;
        } else {
            breakdown.modded += 1;
        }
    }

    known_pid_clean_mode.retain(|pid, _| active_pids.contains(pid));
    counts.long = counts.long_breakdown.total();
    counts.ultra = counts.ultra_breakdown.total();
    counts
}

/// Launches the official Windows OTClient `.exe` directly (Multi-Client supported)
/// with `XXXOTS_CLEAN` set to `"1"` (clean) or `"0"` (BarbelMods), returning the spawned PID.
pub fn spawn_windows_client(
    folder: &Path,
    executable_name: &str,
    clean_mode: bool,
) -> Result<u32, String> {
    let exe_path = folder.join(executable_name);
    if !exe_path.is_file() {
        return Err(format!(
            "Nie znaleziono pliku wykonywalnego klienta: {}",
            exe_path.display()
        ));
    }

    let mut cmd = Command::new(&exe_path);
    cmd.current_dir(folder);
    cmd.env("XXXOTS_CLEAN", if clean_mode { "1" } else { "0" });
    let child = cmd
        .spawn()
        .map_err(|e| format!("Nie udało się uruchomić {}: {}", executable_name, e))?;

    Ok(child.id())
}

/// Spawns a detached hidden Windows background watcher (UTF-8 BOM `.ps1` + named single-instance
/// OS mutex) that waits until all tracked client `.exe` processes inside `portable_root` exit,
/// then relaunches the launcher `.exe`.
pub fn spawn_relaunch_watcher_windows(
    portable_root: &Path,
    client_exe_paths: &[PathBuf],
) -> Result<(), String> {
    #[cfg(target_os = "windows")]
    {
        let launcher_exe = std::env::current_exe()
            .map_err(|e| format!("Nie można ustalić ścieżki launchera: {}", e))?;
        let ps_body =
            build_relaunch_watcher_script(portable_root, &launcher_exe, client_exe_paths);

        let script_path =
            std::env::temp_dir().join(format!("xxxots_relaunch_{}.ps1", Uuid::new_v4()));
        fs::write(&script_path, ps_body.as_bytes())
            .map_err(|e| format!("Nie można zapisać skryptu obserwatora w TEMP: {}", e))?;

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
        if let Err(e) = cmd.spawn() {
            let _ = fs::remove_file(&script_path);
            return Err(format!("Nie udało się uruchomić obserwatora relaunch: {}", e));
        }
        Ok(())
    }

    #[cfg(not(target_os = "windows"))]
    {
        let _ = (portable_root, client_exe_paths);
        Ok(())
    }
}

pub fn open_in_file_manager(path: &Path) -> Result<(), String> {
    if !path.exists() {
        let _ = fs::create_dir_all(path);
    }

    #[cfg(target_os = "windows")]
    {
        Command::new("explorer.exe")
            .arg(path)
            .spawn()
            .map_err(|e| format!("Nie udało się otworzyć Eksploratora: {}", e))?;
        return Ok(());
    }

    #[cfg(not(target_os = "windows"))]
    {
        let _ = path;
        Ok(())
    }
}

fn normalize_windows_style_path(raw: &str) -> String {
    let trimmed = raw
        .trim()
        .trim_start_matches(r"\\?\")
        .replace('/', "\\");
    trimmed.trim_end_matches('\\').to_ascii_lowercase()
}

/// Validates whether a directory itself (if emptied) is safe to remove as a dedicated portable
/// XXXOTS directory — strictly refusing drive roots, system directories, user profile roots,
/// Desktop, Downloads, Documents, OneDrive, and generic top-level folders such as `C:\Games`.
pub(crate) fn validate_safe_portable_uninstall_target(dir: &Path) -> Result<(), String> {
    let canonical = dir.canonicalize().unwrap_or_else(|_| dir.to_path_buf());
    let raw_text = canonical.to_string_lossy().to_string();
    let clean_text = raw_text.trim_start_matches(r"\\?\").to_string();
    let lower = normalize_windows_style_path(&clean_text);

    // Split normalized segments (e.g. ["c:", "games", "xxxots"] or ["home", "user", "xxxots"])
    let segments: Vec<&str> = lower.split('\\').filter(|s| !s.is_empty()).collect();

    // Must have at least 3 segments (e.g. `c:\games\xxxots`) so drive roots (`c:\`) and
    // top-level folders (`c:\games`, `c:\windows`, `c:\users`) are never eligible for removal.
    if segments.len() < 3 {
        return Err(format!(
            "Odmowa usunięcia katalogu głównego lub zbyt płytkiego folderu: {}",
            clean_text
        ));
    }

    // Refuse Windows system subtrees and user profile root (`C:\Users\<name>`)
    if segments[1] == "windows"
        || segments[1] == "program files"
        || segments[1] == "program files (x86)"
        || segments[1] == "programdata"
        || segments[1] == "perflogs"
        || segments[1] == "recovery"
        || segments[1] == "system volume information"
    {
        return Err(format!(
            "Odmowa usunięcia katalogu systemowego: {}",
            clean_text
        ));
    }

    if segments[1] == "users" && segments.len() <= 3 {
        return Err(format!(
            "Odmowa usunięcia katalogu profilu użytkownika: {}",
            clean_text
        ));
    }

    // Refuse well-known personal/shared folders (Desktop, Downloads, Documents, OneDrive, Games, Temp, AppData)
    let last_seg = *segments.last().unwrap_or(&"");
    for forbidden_leaf in [
        "desktop",
        "pulpit",
        "downloads",
        "pobrane",
        "documents",
        "my documents",
        "dokumenty",
        "pictures",
        "obrazy",
        "videos",
        "wideo",
        "music",
        "muzyka",
        "onedrive",
        "games",
        "gry",
        "temp",
        "tmp",
        "appdata",
        "roaming",
        "local",
        "public",
    ] {
        if last_seg == forbidden_leaf {
            return Err(format!(
                "Odmowa usunięcia folderu użytkownika lub współdzielonego: {}",
                clean_text
            ));
        }
    }

    for env_key in ["USERPROFILE", "APPDATA", "LOCALAPPDATA", "TEMP", "TMP", "PUBLIC"] {
        if let Ok(val) = std::env::var(env_key) {
            let env_norm = normalize_windows_style_path(&val);
            if !env_norm.is_empty() && lower == env_norm {
                return Err(format!(
                    "Odmowa usunięcia folderu systemowego/profilu: {}",
                    clean_text
                ));
            }
        }
    }

    Ok(())
}

/// Removes OTClient & launcher user data from `%APPDATA%` and `%LOCALAPPDATA%`, then spawns a
/// detached PowerShell cleanup script (UTF-8 BOM, `-LiteralPath`, zero `cmd.exe`) that waits for
/// this launcher PID to exit, removes ONLY known XXXOTS client folders, launcher config files, and
/// the launcher `.exe` itself, and removes `portable_root` ONLY if it is dedicated & now empty.
pub fn execute_full_uninstall_windows(
    portable_root: &Path,
    known_server_folders: &[String],
) -> Result<(), String> {
    // Allow deleting known XXXOTS artifacts safely even if the user ran the portable `.exe` from
    // Desktop/Downloads/C:\Games, while refusing to delete `portable_root` itself unless it is
    // both a safe dedicated folder AND completely empty after artifact cleanup.
    let can_remove_root_if_empty = validate_safe_portable_uninstall_target(portable_root).is_ok();

    // Still hard-refuse if portable_root is a drive root or Windows system root (e.g. C:\ or C:\Windows)
    let root_norm = normalize_windows_style_path(&portable_root.to_string_lossy());
    let root_segs: Vec<&str> = root_norm.split('\\').filter(|s| !s.is_empty()).collect();
    if root_segs.len() < 2
        || matches!(
            root_segs.get(1).copied(),
            Some("windows") | Some("program files") | Some("program files (x86)") | Some("programdata")
        )
    {
        return Err(format!(
            "Odmowa odinstalowania z katalogu systemowego: {}",
            portable_root.display()
        ));
    }

    // 1. Delete exclusively XXXOTS-owned user data directories in %APPDATA% and %LOCALAPPDATA%
    for env_key in ["APPDATA", "LOCALAPPDATA"] {
        if let Ok(base) = std::env::var(env_key) {
            let base_path = PathBuf::from(base);
            for folder in &USER_DATA_DIR_NAMES {
                let candidate = base_path.join(folder);
                if candidate.is_dir() {
                    let _ = fs::remove_dir_all(&candidate);
                }
            }
        }
    }

    // 2. Spawn detached PowerShell cleanup script (no cmd.exe injection, never deletes unrelated files)
    #[cfg(target_os = "windows")]
    {
        let root_canonical = portable_root
            .canonicalize()
            .unwrap_or_else(|_| portable_root.to_path_buf());
        let current_exe = std::env::current_exe().ok();
        let old_pid = std::process::id();

        let mut dir_targets: Vec<PathBuf> = Vec::new();
        let mut seen_dirs: HashSet<String> = HashSet::new();
        for name in known_server_folders
            .iter()
            .map(String::as_str)
            .chain(PROFILES.iter().map(|p| p.default_folder_name))
        {
            if name.is_empty()
                || name == "."
                || name == ".."
                || name.contains('/')
                || name.contains('\\')
                || name.contains(':')
            {
                continue;
            }
            if seen_dirs.insert(name.to_ascii_lowercase()) {
                dir_targets.push(root_canonical.join(name));
            }
        }
        dir_targets.push(root_canonical.join(crate::barbel_mods::BARBEL_BACKUP_DIR));

        let mut file_targets: Vec<PathBuf> = vec![
            root_canonical.join("launcher_settings.json"),
            root_canonical.join("launcher_meta.json"),
            root_canonical.join("protection_rules.local.json"),
            root_canonical.join("launcher_otc_xxx.json"),
            root_canonical.join("launcher_otc_ultra.json"),
            root_canonical.join("launcher_barbel_mods_long.json"),
            root_canonical.join("launcher_barbel_mods_ultra.json"),
        ];
        if let Ok(entries) = fs::read_dir(&root_canonical) {
            for entry in entries.flatten() {
                let name = entry.file_name().to_string_lossy().to_string();
                if name.starts_with(crate::protection::INVALID_RULES_BACKUP_PREFIX) {
                    file_targets.push(entry.path());
                }
            }
        }
        if let Some(ref exe_path) = current_exe {
            file_targets.push(exe_path.clone());
            if let Some(exe_name) = exe_path.file_name().and_then(|n| n.to_str()) {
                file_targets.push(exe_path.with_file_name(format!("{}.new", exe_name)));
                file_targets.push(exe_path.with_file_name(format!("{}.old", exe_name)));
            }
        }

        let dirs_ps = dir_targets
            .iter()
            .map(|p| ps_single_quote(p))
            .collect::<Vec<_>>()
            .join(", ");
        let files_ps = file_targets
            .iter()
            .map(|p| ps_single_quote(p))
            .collect::<Vec<_>>()
            .join(", ");

        let script_path =
            std::env::temp_dir().join(format!("xxxots_uninstall_{}.ps1", Uuid::new_v4()));

        let ps_body = format!(
            "\u{FEFF}$ErrorActionPreference = 'SilentlyContinue'\r\n\
$oldPid = {old_pid}\r\n\
$root = {root}\r\n\
$removeRootIfEmpty = {remove_root}\r\n\
$dirs = @({dirs})\r\n\
$files = @({files})\r\n\
\r\n\
for ($i = 0; $i -lt 150; $i++) {{\r\n\
  if (-not (Get-Process -Id $oldPid -ErrorAction SilentlyContinue)) {{ break }}\r\n\
  Start-Sleep -Milliseconds 200\r\n\
}}\r\n\
Start-Sleep -Milliseconds 300\r\n\
\r\n\
foreach ($d in $dirs) {{\r\n\
  if ($d -and (Test-Path -LiteralPath $d)) {{\r\n\
    Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue\r\n\
  }}\r\n\
}}\r\n\
\r\n\
foreach ($f in $files) {{\r\n\
  if ($f -and (Test-Path -LiteralPath $f)) {{\r\n\
    for ($attempt = 0; $attempt -lt 20; $attempt++) {{\r\n\
      Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue\r\n\
      if (-not (Test-Path -LiteralPath $f)) {{ break }}\r\n\
      Start-Sleep -Milliseconds 200\r\n\
    }}\r\n\
  }}\r\n\
}}\r\n\
\r\n\
if ($removeRootIfEmpty -and (Test-Path -LiteralPath $root)) {{\r\n\
  $remaining = @(Get-ChildItem -LiteralPath $root -Force -ErrorAction SilentlyContinue)\r\n\
  if ($remaining.Count -eq 0) {{\r\n\
    Remove-Item -LiteralPath $root -Force -ErrorAction SilentlyContinue\r\n\
  }}\r\n\
}}\r\n\
\r\n\
Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue\r\n",
            old_pid = old_pid,
            root = ps_single_quote(&root_canonical),
            remove_root = if can_remove_root_if_empty { "$true" } else { "$false" },
            dirs = dirs_ps,
            files = files_ps,
        );

        fs::write(&script_path, ps_body.as_bytes())
            .map_err(|e| format!("Nie można zapisać skryptu czyszczenia w TEMP: {}", e))?;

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
            .map_err(|e| format!("Nie udało się uruchomić procedury czyszczenia: {}", e))?;
    }

    #[cfg(not(target_os = "windows"))]
    {
        let _ = (known_server_folders, can_remove_root_if_empty);
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_unsafe_uninstall_roots() {
        assert!(validate_safe_portable_uninstall_target(Path::new(r"C:\")).is_err());
        assert!(validate_safe_portable_uninstall_target(Path::new(r"C:\Games")).is_err());
        assert!(validate_safe_portable_uninstall_target(Path::new(r"C:\Windows")).is_err());
        assert!(validate_safe_portable_uninstall_target(Path::new(r"C:\Program Files")).is_err());
        assert!(validate_safe_portable_uninstall_target(Path::new(r"C:\Users\Player")).is_err());
        assert!(
            validate_safe_portable_uninstall_target(Path::new(r"C:\Users\Player\Desktop")).is_err()
        );
        assert!(
            validate_safe_portable_uninstall_target(Path::new(r"C:\Users\Player\Downloads"))
                .is_err()
        );
        assert!(
            validate_safe_portable_uninstall_target(Path::new(r"C:\Users\Player\Documents"))
                .is_err()
        );
        assert!(
            validate_safe_portable_uninstall_target(Path::new(r"C:\Users\Player\OneDrive"))
                .is_err()
        );
    }

    #[test]
    fn allows_dedicated_portable_folder() {
        assert!(
            validate_safe_portable_uninstall_target(Path::new(r"C:\Games\XXXOTS")).is_ok()
        );
        assert!(
            validate_safe_portable_uninstall_target(Path::new(r"D:\Tibia\XXXOTS-Launcher")).is_ok()
        );
    }

    #[test]
    fn full_uninstall_never_targets_generic_otclient_dirs() {
        for dir in USER_DATA_DIR_NAMES {
            assert!(
                !dir.eq_ignore_ascii_case("otclient"),
                "Generic OTClient directory must never be deleted by XXXOTS full uninstall"
            );
        }
    }

    #[test]
    fn relaunch_watcher_script_uses_utf8_bom_and_single_instance_mutex() {
        let root = Path::new(r"C:\Users\Łukasz\Gry\XXXOTS");
        let exe = Path::new(r"C:\Users\Łukasz\Gry\XXXOTS\XXXOTS-Launcher.exe");
        let clients = vec![PathBuf::from(
            r"C:\Users\Łukasz\Gry\XXXOTS\XXXOTS-OTClient\XXXOTS-OTClient.exe",
        )];
        let script = build_relaunch_watcher_script(root, exe, &clients);
        assert!(script.starts_with('\u{FEFF}'));
        assert!(script.contains("System.Threading.Mutex"));
        assert!(script.contains(r"Local\XXXOTS_RelaunchWatcher_"));
        assert!(script.contains("łukasz"));
        assert!(script.contains("$PSCommandPath"));
    }

    #[test]
    fn powershell_literals_double_every_single_quote_variant() {
        assert_eq!(ps_single_quote_str(r"C:\Gry\O'Neil"), r"'C:\Gry\O''Neil'");
        assert_eq!(ps_single_quote_str("C:\\Gracz’s"), "'C:\\Gracz’’s'");
    }
}

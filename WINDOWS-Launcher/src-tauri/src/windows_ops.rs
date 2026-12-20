use crate::models::{PROFILES, RunningCounts};
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use sysinfo::{ProcessesToUpdate, System};

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;
#[cfg(target_os = "windows")]
const DETACHED_PROCESS: u32 = 0x0000_0008;

/// Portable root is strictly the folder containing the launcher `.exe` (e.g. `C:\Games\XXXOTS`).
pub fn resolve_portable_root() -> PathBuf {
    std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|dir| dir.to_path_buf()))
        .or_else(|| std::env::current_dir().ok())
        .unwrap_or_else(|| PathBuf::from("."))
}

pub fn is_dir_writable(dir: &Path) -> bool {
    let probe = dir.join(".xxxots_write_probe.tmp");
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

/// Counts running Windows OTClient instances for both `long` and `ultra` by exact executable path.
pub fn count_running_clients(
    portable_root: &Path,
    folder_overrides: &HashMap<String, String>,
    exe_overrides: &HashMap<String, String>,
) -> RunningCounts {
    let mut sys = System::new();
    sys.refresh_processes(ProcessesToUpdate::All, true);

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

    let mut counts = RunningCounts::default();
    for proc in sys.processes().values() {
        if let Some(exe_path) = proc.exe() {
            let norm = normalize_cmp_path(exe_path);
            if target_paths.get("long").map(|t| *t == norm).unwrap_or(false) {
                counts.long += 1;
            } else if target_paths.get("ultra").map(|t| *t == norm).unwrap_or(false) {
                counts.ultra += 1;
            }
        }
    }

    counts
}

/// Launches the official Windows OTClient `.exe` directly (Multi-Client supported).
pub fn spawn_windows_client(folder: &Path, executable_name: &str) -> Result<(), String> {
    let exe_path = folder.join(executable_name);
    if !exe_path.is_file() {
        return Err(format!(
            "Nie znaleziono pliku wykonywalnego klienta: {}",
            exe_path.display()
        ));
    }

    let mut cmd = Command::new(&exe_path);
    cmd.current_dir(folder);
    cmd.spawn()
        .map_err(|e| format!("Nie udało się uruchomić {}: {}", executable_name, e))?;

    Ok(())
}

/// Spawns a detached hidden Windows background watcher that waits until all tracked client `.exe`
/// processes inside `portable_root` exit, then relaunches the launcher `.exe`.
pub fn spawn_relaunch_watcher_windows(
    portable_root: &Path,
    client_exe_paths: &[PathBuf],
) -> Result<(), String> {
    #[cfg(target_os = "windows")]
    {
        let launcher_exe = std::env::current_exe()
            .map_err(|e| format!("Nie można ustalić ścieżki launchera: {}", e))?;
        let launcher_str = launcher_exe.to_string_lossy().replace('\'', "''");
        let targets_ps = client_exe_paths
            .iter()
            .map(|p| format!("'{}'", p.to_string_lossy().replace('\'', "''").to_lowercase()))
            .collect::<Vec<_>>()
            .join(", ");

        let ps_script = format!(
            "$targets = @({targets}); Start-Sleep -Milliseconds 1200; \
             while ($true) {{ \
               $alive = $false; \
               Get-CimInstance Win32_Process | ForEach-Object {{ \
                 if ($_.ExecutablePath -and ($targets -contains $_.ExecutablePath.ToLower())) {{ $alive = $true }} \
               }}; \
               if (-not $alive) {{ break }}; \
               Start-Sleep -Seconds 2 \
             }}; \
             if (Test-Path '{launcher}') {{ Start-Process -FilePath '{launcher}' -WorkingDirectory '{root}' }}",
            targets = targets_ps,
            launcher = launcher_str,
            root = portable_root.to_string_lossy().replace('\'', "''")
        );

        let mut cmd = Command::new("powershell.exe");
        cmd.args([
            "-NoProfile",
            "-NonInteractive",
            "-WindowStyle",
            "Hidden",
            "-Command",
            &ps_script,
        ]);
        cmd.creation_flags(CREATE_NO_WINDOW | DETACHED_PROCESS);
        cmd.spawn()
            .map_err(|e| format!("Nie udało się uruchomić obserwatora relaunch: {}", e))?;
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

pub fn open_file_default_editor(file_path: &Path) -> Result<(), String> {
    #[cfg(target_os = "windows")]
    {
        Command::new("cmd.exe")
            .args(["/C", "start", "", &file_path.to_string_lossy()])
            .creation_flags(CREATE_NO_WINDOW)
            .spawn()
            .map_err(|e| format!("Nie udało się otworzyć pliku: {}", e))?;
        return Ok(());
    }

    #[cfg(not(target_os = "windows"))]
    {
        let _ = file_path;
        Ok(())
    }
}

/// Validates that a directory is a safe portable XXXOTS folder and never a drive root or Windows system folder.
fn validate_safe_portable_uninstall_target(dir: &Path) -> Result<(), String> {
    let canonical = dir
        .canonicalize()
        .unwrap_or_else(|_| dir.to_path_buf());
    let text = canonical
        .to_string_lossy()
        .trim_start_matches(r"\\?\")
        .to_string();

    // Must never be a drive root like "C:\" or shallow system folder
    let depth = canonical.components().count();
    if depth < 3 {
        return Err(format!(
            "Odmowa usunięcia katalogu głównego lub systemowego: {}",
            text
        ));
    }

    let lower = text.to_ascii_lowercase();
    for forbidden in [
        "\\windows",
        "\\program files",
        "\\program files (x86)",
        "\\programdata",
    ] {
        if lower.ends_with(forbidden) {
            return Err(format!("Odmowa usunięcia folderu systemowego: {}", text));
        }
    }

    Ok(())
}

/// Removes OTClient & launcher user data from %APPDATA% and %LOCALAPPDATA%, then spawns a detached
/// Windows cleanup script that removes the entire portable XXXOTS folder and the launcher `.exe` itself.
pub fn execute_full_uninstall_windows(portable_root: &Path) -> Result<(), String> {
    validate_safe_portable_uninstall_target(portable_root)?;

    // 1. Delete OTClient & launcher OS user data directories in %APPDATA% and %LOCALAPPDATA%
    let user_data_names = [
        "OTClient",
        "otclient",
        "XXXOTS",
        "XXXOTS-OTClient",
        "XXXOTSULTRA-OTClient",
        "com.xxxots.launcher.win",
        "XXXOTS Launcher",
    ];

    for env_key in ["APPDATA", "LOCALAPPDATA"] {
        if let Ok(base) = std::env::var(env_key) {
            let base_path = PathBuf::from(base);
            for folder in &user_data_names {
                let candidate = base_path.join(folder);
                if candidate.is_dir() {
                    let _ = fs::remove_dir_all(&candidate);
                }
            }
        }
    }

    // 2. Spawn detached cmd.exe self-delete script after short delay so launcher .exe unlocks first
    #[cfg(target_os = "windows")]
    {
        let root_str = portable_root
            .canonicalize()
            .unwrap_or_else(|_| portable_root.to_path_buf())
            .to_string_lossy()
            .trim_start_matches(r"\\?\")
            .to_string();

        let script = format!(
            "ping 127.0.0.1 -n 3 >nul & rmdir /s /q \"{}\"",
            root_str
        );

        let mut cmd = Command::new("cmd.exe");
        cmd.args(["/C", &script]);
        cmd.current_dir(std::env::temp_dir());
        cmd.creation_flags(CREATE_NO_WINDOW | DETACHED_PROCESS);
        cmd.spawn()
            .map_err(|e| format!("Nie udało się uruchomić procedury czyszczenia: {}", e))?;
    }

    Ok(())
}

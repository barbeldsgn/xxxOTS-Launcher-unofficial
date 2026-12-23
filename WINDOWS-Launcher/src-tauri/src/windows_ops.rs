use crate::models::{PROFILES, RunningCounts};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use sysinfo::{ProcessRefreshKind, ProcessesToUpdate, System, UpdateKind};

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;
#[cfg(target_os = "windows")]
const DETACHED_PROCESS: u32 = 0x0000_0008;

const BARBEL_XXXOTSRC_LUA: &str = r#"if os.getenv("XXXOTS_CLEAN") == "1" then
  g_logger.info('[BarbelMods] Tryb czystego klienta (PPM) - pominieto.')
  return
end

dofile('/mods/game_barbel/loader.lua')
"#;

const BARBEL_LOADER_LUA: &str = r#"local ROOT_DIR = '/mods/game_barbel'

local function loadFolder(dir, stats)
  local entries = g_resources.listDirectoryFiles(dir)
  table.sort(entries)

  for _, name in ipairs(entries) do
    local path = dir .. '/' .. name
    if g_resources.directoryExists(path) then
      loadFolder(path, stats)
    elseif name:ends('.lua') and path ~= (ROOT_DIR .. '/loader.lua') then
      local ok, err = pcall(dofile, path)
      if ok then
        stats.ok = stats.ok + 1
      else
        stats.fail = stats.fail + 1
        g_logger.error('[BarbelMods] BLAD w ' .. path .. ': ' .. tostring(err))
      end
    end
  end
end

function init()
  if _G.BARBEL_MODS_LOADED then
    return
  end

  if os.getenv("XXXOTS_CLEAN") == "1" then
    g_logger.info('[BarbelMods] Tryb czystego klienta - pominieto.')
    return
  end

  _G.BARBEL_MODS_LOADED = true
  local stats = { ok = 0, fail = 0 }
  loadFolder(ROOT_DIR, stats)
  g_logger.info(string.format('[BarbelMods] Zaladowano %d plikow (bledow: %d).', stats.ok, stats.fail))
end

init()
"#;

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

/// Ensures the basic BarbelMods scaffold (`mods/game_barbel`, `mods/xxxotsrc.lua`,
/// `mods/game_barbel/loader.lua`) exists inside an installed client folder.
/// Never overwrites existing files. Returns relative paths of newly created files.
pub fn ensure_barbel_mods_scaffold(folder: &Path) -> Result<Vec<String>, String> {
    if !folder.join("init.lua").is_file() {
        return Ok(Vec::new());
    }

    let mods_dir = folder.join("mods");
    let barbel_dir = mods_dir.join("game_barbel");
    if !barbel_dir.is_dir() {
        fs::create_dir_all(&barbel_dir)
            .map_err(|e| format!("Nie udało się utworzyć folderu mods/game_barbel: {}", e))?;
    }

    let mut created = Vec::new();

    let rc_path = mods_dir.join("xxxotsrc.lua");
    if !rc_path.exists() {
        fs::write(&rc_path, BARBEL_XXXOTSRC_LUA)
            .map_err(|e| format!("Nie udało się utworzyć mods/xxxotsrc.lua: {}", e))?;
        created.push("mods/xxxotsrc.lua".to_string());
    }

    let loader_path = barbel_dir.join("loader.lua");
    if !loader_path.exists() {
        fs::write(&loader_path, BARBEL_LOADER_LUA)
            .map_err(|e| format!("Nie udało się utworzyć mods/game_barbel/loader.lua: {}", e))?;
        created.push("mods/game_barbel/loader.lua".to_string());
    }

    Ok(created)
}

/// Counts running Windows OTClient instances for both `long` and `ultra` by exact executable path,
/// classifying each running PID into modded (BarbelMods) vs clean (`XXXOTS_CLEAN=1`).
pub fn count_running_clients(
    portable_root: &Path,
    folder_overrides: &HashMap<String, String>,
    exe_overrides: &HashMap<String, String>,
    known_pid_clean_mode: &mut HashMap<u32, bool>,
) -> RunningCounts {
    let mut sys = System::new();
    let refresh_kind = ProcessRefreshKind::nothing()
        .with_exe(UpdateKind::OnlyIfNotSet)
        .with_environ(UpdateKind::OnlyIfNotSet);
    sys.refresh_processes_specifics(ProcessesToUpdate::All, true, refresh_kind);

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
    let mut active_pids: HashSet<u32> = HashSet::new();

    for (pid, proc) in sys.processes() {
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
                let is_clean = match known_pid_clean_mode.get(&pid_u32).copied() {
                    Some(v) => v,
                    None => {
                        let detected_clean = proc.environ().iter().any(|kv| {
                            kv.to_string_lossy().eq_ignore_ascii_case("XXXOTS_CLEAN=1")
                        });
                        known_pid_clean_mode.insert(pid_u32, detected_clean);
                        detected_clean
                    }
                };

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
             if (Test-Path '{launcher}') {{ Start-Process -FilePath '{launcher}' -ArgumentList '--from-game-exit' -WorkingDirectory '{root}' }}",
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

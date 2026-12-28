use serde::{Deserialize, Serialize};
use std::collections::HashMap;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LauncherConfigJson {
    pub otclient: OtClientConfigJson,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OtClientConfigJson {
    pub version: String,
    pub url: String,
    pub sha256: String,
    pub files_url: Option<String>,
    pub files_sha256: Option<String>,
    pub executable: Option<String>,
    pub folder: Option<String>,
    pub size_mb: Option<u64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FileManifestJson {
    pub format: Option<u32>,
    pub zip_sha256: Option<String>,
    pub zip_size: Option<u64>,
    pub empty_dirs: Option<Vec<String>>,
    pub files: Vec<RemoteFileEntry>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RemoteFileEntry {
    pub p: String,
    pub s: u64,
    pub h: String,
    pub o: u64,
    pub c: u64,
    pub m: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VersionStateJson {
    pub version: String,
    pub updated_at: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct PendingUpdateCelebration {
    pub from_version: String,
    pub to_version: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LauncherMetaJson {
    #[serde(default)]
    pub last_updated: HashMap<String, String>,
    #[serde(default)]
    pub pending_update_celebration: Option<PendingUpdateCelebration>,
    #[serde(default)]
    pub skipped_launcher_version: Option<String>,
    #[serde(default)]
    pub pending_layout_transition: Option<String>,
    /// Wersja launchera, której podmiana się nie powiodła — nie instalujemy jej automatycznie.
    #[serde(default)]
    pub failed_launcher_version: Option<String>,
    /// Serwery, na których po wyłączeniu BarbelMods został nieprzywrócony `mods/xxxotsrc.lua`.
    #[serde(default)]
    pub pending_baseline_restore: Vec<String>,
}

#[derive(Debug, Clone, Copy)]
pub struct ServerProfileDef {
    pub id: &'static str,
    pub title: &'static str,
    pub display_name: &'static str,
    pub launcher_json_url: &'static str,
    pub default_folder_name: &'static str,
    pub default_executable: &'static str,
    pub state_file_name: &'static str,
}

pub const PROFILES: [ServerProfileDef; 2] = [
    ServerProfileDef {
        id: "long",
        title: "XXXOTS",
        display_name: "XXXOTS Long",
        launcher_json_url: "https://raw.githubusercontent.com/Naroxx/xxxots/main/config/launcher.json",
        default_folder_name: "XXXOTS-OTClient",
        default_executable: "XXXOTS-OTClient.exe",
        state_file_name: "launcher_otc_xxx.json",
    },
    ServerProfileDef {
        id: "ultra",
        title: "XXXOTS ULTRA",
        display_name: "XXXOTS ULTRA",
        launcher_json_url: "https://raw.githubusercontent.com/Naroxx/xxxotsultra/main/config/launcher.json",
        default_folder_name: "XXXOTSULTRA-OTClient",
        default_executable: "XXXOTSULTRA-OTClient.exe",
        state_file_name: "launcher_otc_ultra.json",
    },
];

pub fn profile_by_id(id: &str) -> Option<&'static ServerProfileDef> {
    PROFILES.iter().find(|p| p.id == id)
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ServerRuntimeState {
    pub local_version: String,
    pub last_updated_text: String,
    pub remote_version: Option<String>,
    pub remote_size_mb: Option<u64>,
    pub executable_name: String,
    pub folder_name: String,
    pub has_client_files: bool,
    pub has_executable: bool,
    pub delta_files_count: usize,
    pub delta_download_bytes: u64,
    #[serde(default)]
    pub official_delta_files_count: usize,
    #[serde(default)]
    pub official_delta_download_bytes: u64,
    #[serde(default)]
    pub barbel_mods_installed_version: Option<String>,
    #[serde(default = "default_dash")]
    pub barbel_mods_last_updated_text: String,
    #[serde(default)]
    pub barbel_mods_has_files: bool,
    #[serde(default)]
    pub barbel_mods_remote_version: Option<String>,
    #[serde(default)]
    pub barbel_mods_wiki_date: Option<String>,
    #[serde(default)]
    pub barbel_mods_delta_files_count: usize,
    #[serde(default)]
    pub barbel_mods_delta_download_bytes: u64,
    #[serde(default)]
    pub barbel_mods_stale_count: usize,
    #[serde(default)]
    pub barbel_mods_error: Option<String>,
    pub is_checking: bool,
    pub error_text: Option<String>,
    pub needs_update: bool,
    #[serde(default)]
    pub online_players: Option<u32>,
}

fn default_dash() -> String {
    "—".to_string()
}

impl ServerRuntimeState {
    pub fn initial(prof: &ServerProfileDef) -> Self {
        Self {
            local_version: "brak".to_string(),
            last_updated_text: "—".to_string(),
            remote_version: None,
            remote_size_mb: None,
            executable_name: prof.default_executable.to_string(),
            folder_name: prof.default_folder_name.to_string(),
            has_client_files: false,
            has_executable: false,
            delta_files_count: 0,
            delta_download_bytes: 0,
            official_delta_files_count: 0,
            official_delta_download_bytes: 0,
            barbel_mods_installed_version: None,
            barbel_mods_last_updated_text: "—".to_string(),
            barbel_mods_has_files: false,
            barbel_mods_remote_version: None,
            barbel_mods_wiki_date: None,
            barbel_mods_delta_files_count: 0,
            barbel_mods_delta_download_bytes: 0,
            barbel_mods_stale_count: 0,
            barbel_mods_error: None,
            is_checking: false,
            error_text: None,
            needs_update: true,
            online_players: None,
        }
    }

    pub fn recompute_needs_update(&mut self) {
        if !self.has_client_files || !self.has_executable {
            self.needs_update = true;
            return;
        }
        if self.official_delta_files_count > 0
            || self.barbel_mods_delta_files_count > 0
            || self.barbel_mods_stale_count > 0
            || self.delta_files_count > 0
        {
            self.needs_update = true;
            return;
        }
        if let Some(ref rv) = self.remote_version {
            if self.local_version != *rv {
                self.needs_update = true;
                return;
            }
        }
        self.needs_update = false;
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LauncherSettings {
    #[serde(default = "default_server_id")]
    pub default_server_id: String,
    #[serde(default = "default_true")]
    pub enable_animations: bool,
    #[serde(default = "default_true")]
    pub reactivate_on_clients_closed: bool,
    #[serde(default)]
    pub auto_close_on_play: bool,
    #[serde(default)]
    pub relaunch_on_clients_closed: bool,
    #[serde(default = "default_true")]
    pub auto_check_launcher_updates: bool,
    #[serde(default)]
    pub auto_install_launcher_updates: bool,
    #[serde(default = "default_true")]
    pub enable_barbel_mods_long: bool,
    #[serde(default)]
    pub enable_barbel_mods_ultra: bool,
    #[serde(default)]
    pub single_server_mode: bool,
}

fn default_server_id() -> String {
    "long".to_string()
}

fn default_true() -> bool {
    true
}

impl Default for LauncherSettings {
    fn default() -> Self {
        Self {
            default_server_id: "long".to_string(),
            enable_animations: true,
            reactivate_on_clients_closed: true,
            auto_close_on_play: false,
            relaunch_on_clients_closed: false,
            auto_check_launcher_updates: true,
            auto_install_launcher_updates: false,
            enable_barbel_mods_long: true,
            enable_barbel_mods_ultra: false,
            single_server_mode: false,
        }
    }
}

impl LauncherSettings {
    pub fn barbel_mods_enabled_for(&self, server_id: &str) -> bool {
        if server_id == "ultra" {
            self.enable_barbel_mods_ultra
        } else {
            self.enable_barbel_mods_long
        }
    }

    pub fn any_barbel_mods_enabled(&self) -> bool {
        self.enable_barbel_mods_long || self.enable_barbel_mods_ultra
    }

    /// Parses persisted `launcher_settings.json`, migrating legacy single-toggle
    /// `enableBarbelMods` into per-server `enableBarbelModsLong` / `enableBarbelModsUltra`.
    pub fn from_json_str(raw: &str) -> Option<Self> {
        let mut parsed = serde_json::from_str::<LauncherSettings>(raw).ok()?;
        if let Ok(val) = serde_json::from_str::<serde_json::Value>(raw) {
            if let Some(obj) = val.as_object() {
                if !obj.contains_key("enableBarbelModsLong") {
                    if let Some(legacy) = obj.get("enableBarbelMods").and_then(|v| v.as_bool()) {
                        parsed.enable_barbel_mods_long = legacy;
                    }
                }
            }
        }
        Some(parsed)
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DisableBarbelModsResult {
    pub protection: ProtectionState,
    pub removed_items: Vec<String>,
    pub restored_baseline_files: usize,
    #[serde(default)]
    pub warnings: Vec<String>,
    /// Informacje niebędące błędem, np. gdzie leży kopia plików użytkownika.
    #[serde(default)]
    pub notices: Vec<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProtectionRuleSet {
    #[serde(default)]
    pub version: u32,
    #[serde(default, alias = "do_not_delete")]
    pub do_not_delete: Vec<String>,
    #[serde(default, alias = "do_not_modify")]
    pub do_not_modify: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProtectionState {
    pub defaults: ProtectionRuleSet,
    pub local: ProtectionRuleSet,
    pub local_file_path: String,
    pub portable_root: String,
    /// Powód, dla którego pliku reguł nie dało się wczytać (wtedy `local` to reguły domyślne).
    #[serde(default)]
    pub load_error: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct RunningClientBreakdown {
    pub modded: usize,
    pub clean: usize,
}

impl RunningClientBreakdown {
    pub fn total(&self) -> usize {
        self.modded + self.clean
    }
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct RunningCounts {
    pub long: usize,
    pub ultra: usize,
    pub long_breakdown: RunningClientBreakdown,
    pub ultra_breakdown: RunningClientBreakdown,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UpdateProgressPayload {
    pub server_id: String,
    pub is_busy: bool,
    pub progress_value: f64,
    pub downloaded_bytes: u64,
    pub total_bytes: u64,
    #[serde(rename = "speedMBps")]
    pub speed_m_bps: f64,
    pub label: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LogLine {
    pub id: u64,
    pub text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ServerStateEvent {
    pub server_id: String,
    pub state: ServerRuntimeState,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CompletedEvent {
    pub server_id: String,
}

/// Prośba o potwierdzenie, gdy aktualizacja chce usunąć podejrzanie dużo plików.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConfirmRemovalsEvent {
    pub server_id: String,
    pub repair: bool,
    pub count: usize,
    pub sample: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LauncherManifestJson {
    #[serde(default)]
    pub version: Option<String>,
    pub windows: Option<LauncherWindowsAssetJson>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LauncherWindowsAssetJson {
    #[serde(default)]
    pub version: Option<String>,
    pub exe_url: String,
    pub exe_sha256: String,
    #[serde(default)]
    pub exe_size: Option<u64>,
    pub patch_from_sha256: Option<String>,
    pub patch_url: Option<String>,
    pub patch_sha256: Option<String>,
    #[serde(default)]
    pub patch_size: Option<u64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LauncherUpdateInfo {
    pub version: String,
    pub current_version: String,
    pub exe_url: String,
    pub exe_sha256: String,
    pub patch_from_sha256: Option<String>,
    pub patch_url: Option<String>,
    pub patch_sha256: Option<String>,
    pub will_use_delta: bool,
    pub can_write: bool,
    pub download_bytes: u64,
    #[serde(default)]
    pub exe_size: u64,
    #[serde(default)]
    pub install_failed_before: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LauncherSelfUpdateProgressPayload {
    pub is_applying: bool,
    pub progress_value: f64,
    pub downloaded_bytes: u64,
    pub total_bytes: u64,
    #[serde(rename = "speedMBps")]
    pub speed_m_bps: f64,
    pub stage: String,
    pub label: String,
    pub error_text: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StartupCheckResult {
    pub status: String,
    pub update: Option<LauncherUpdateInfo>,
    pub show_fullscreen: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct InitialLauncherPayload {
    pub launcher_version: String,
    pub portable_root: String,
    pub is_writable: bool,
    pub launched_from_game_exit: bool,
    pub pending_celebration: Option<PendingUpdateCelebration>,
    pub skipped_launcher_version: Option<String>,
    pub pending_layout_transition: Option<String>,
    pub settings: LauncherSettings,
    pub states: HashMap<String, ServerRuntimeState>,
    pub running_counts: RunningCounts,
    pub protection: ProtectionState,
    pub logs: Vec<LogLine>,
}

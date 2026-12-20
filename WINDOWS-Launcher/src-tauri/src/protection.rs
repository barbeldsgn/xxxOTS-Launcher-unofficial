use crate::models::{ProtectionRuleSet, ProtectionState};
use crate::window_title_mod::WINDOW_TITLE_MOD_REL_DIR;
use globset::{GlobBuilder, GlobSet, GlobSetBuilder};
use std::fs;
use std::path::{Path, PathBuf};

pub const DEFAULT_RULES_FILENAME: &str = "protection_rules.json";
pub const LOCAL_RULES_FILENAME: &str = "protection_rules.local.json";

/// Built-in OTClient player-data protection defaults.
/// Notice: `*.exe` is intentionally NOT in `do_not_modify` so Windows clients always receive
/// official `.exe` updates from the server admin.
pub fn builtin_default_rules() -> ProtectionRuleSet {
    ProtectionRuleSet {
        do_not_modify: vec![
            "config.otml".to_string(),
            "config.ini".to_string(),
            "hotkeys/**".to_string(),
            "characterdata/**".to_string(),
            "**/*.otmm".to_string(),
            "**/*.otcm".to_string(),
            "minimap/**".to_string(),
            "**/*lootlist*".to_string(),
            "mods/xxxotsrc.lua".to_string(),
            format!("{}/**", WINDOW_TITLE_MOD_REL_DIR),
            "data/images/clienticon.png".to_string(),
        ],
        do_not_delete: vec![
            "mods/**".to_string(),
            format!("{}/**", WINDOW_TITLE_MOD_REL_DIR),
            "screenshots/**".to_string(),
            "characterdata/**".to_string(),
            "minimap/**".to_string(),
            "hotkeys/**".to_string(),
            "**/*.otmm".to_string(),
            "**/*.otcm".to_string(),
            "**/*lootlist*".to_string(),
            "config.otml".to_string(),
            "config.ini".to_string(),
            "protection_rules.json".to_string(),
            "protection_rules.local.json".to_string(),
            "launcher_settings.json".to_string(),
        ],
    }
}

pub struct ProtectionMatcher {
    do_not_modify: GlobSet,
    do_not_delete: GlobSet,
}

impl ProtectionMatcher {
    pub fn compile(defaults: &ProtectionRuleSet, local: &ProtectionRuleSet) -> Self {
        let mut modify_builder = GlobSetBuilder::new();
        let mut delete_builder = GlobSetBuilder::new();

        for pat in defaults.do_not_modify.iter().chain(local.do_not_modify.iter()) {
            add_pattern(&mut modify_builder, pat);
        }

        // Anything protected from modification is also protected from deletion
        for pat in defaults
            .do_not_delete
            .iter()
            .chain(local.do_not_delete.iter())
            .chain(defaults.do_not_modify.iter())
            .chain(local.do_not_modify.iter())
        {
            add_pattern(&mut delete_builder, pat);
        }

        // Hardcoded self-protection for local override config files and managed window-title mod
        let managed_mod_glob = format!("{}/**", WINDOW_TITLE_MOD_REL_DIR);
        add_pattern(&mut modify_builder, &managed_mod_glob);
        add_pattern(&mut delete_builder, &managed_mod_glob);
        add_pattern(&mut modify_builder, LOCAL_RULES_FILENAME);
        add_pattern(&mut delete_builder, LOCAL_RULES_FILENAME);
        add_pattern(&mut delete_builder, DEFAULT_RULES_FILENAME);

        Self {
            do_not_modify: modify_builder
                .build()
                .unwrap_or_else(|_| GlobSet::empty()),
            do_not_delete: delete_builder
                .build()
                .unwrap_or_else(|_| GlobSet::empty()),
        }
    }

    /// Returns true when the updater must NOT overwrite this relative path (because it already exists
    /// locally and matches a `do_not_modify` rule).
    pub fn should_skip_modify(&self, rel_path: &str, exists_locally: bool) -> bool {
        if !exists_locally {
            return false;
        }
        let normalized = normalize_rel(rel_path);
        self.do_not_modify.is_match(&normalized)
    }

    /// Returns true when cleanup must NOT delete this extra file even though it is absent from
    /// the server's `.files.gz` manifest.
    pub fn should_skip_delete(&self, rel_path: &str) -> bool {
        let normalized = normalize_rel(rel_path);
        self.do_not_delete.is_match(&normalized)
    }
}

fn normalize_rel(raw: &str) -> String {
    raw.replace('\\', "/").trim_start_matches('/').to_string()
}

fn add_pattern(builder: &mut GlobSetBuilder, raw: &str) {
    let cleaned = raw.trim().replace('\\', "/");
    let trimmed = cleaned.trim_start_matches('/').trim_end_matches('/');
    if trimmed.is_empty() {
        return;
    }

    if let Ok(g) = GlobBuilder::new(trimmed).case_insensitive(true).build() {
        builder.add(g);
    }

    // If the user enters a plain folder path like `mods/xxx_qol`, also match all files inside it
    if !trimmed.contains('*') && !trimmed.contains('?') {
        let dir_glob = format!("{}/**", trimmed);
        if let Ok(g) = GlobBuilder::new(&dir_glob).case_insensitive(true).build() {
            builder.add(g);
        }
    }
}

pub fn ensure_protection_files(portable_root: &Path) -> ProtectionState {
    let default_path = portable_root.join(DEFAULT_RULES_FILENAME);
    let local_path = portable_root.join(LOCAL_RULES_FILENAME);

    let defaults = if default_path.exists() {
        fs::read_to_string(&default_path)
            .ok()
            .and_then(|s| serde_json::from_str::<ProtectionRuleSet>(&s).ok())
            .unwrap_or_else(builtin_default_rules)
    } else {
        let d = builtin_default_rules();
        if let Ok(json) = serde_json::to_string_pretty(&d) {
            let _ = fs::write(&default_path, json);
        }
        d
    };

    let local = if local_path.exists() {
        fs::read_to_string(&local_path)
            .ok()
            .and_then(|s| serde_json::from_str::<ProtectionRuleSet>(&s).ok())
            .unwrap_or_default()
    } else {
        let empty = ProtectionRuleSet::default();
        if let Ok(json) = serde_json::to_string_pretty(&empty) {
            let _ = fs::write(&local_path, json);
        }
        empty
    };

    ProtectionState {
        defaults,
        local,
        local_file_path: local_path.to_string_lossy().to_string(),
        portable_root: portable_root.to_string_lossy().to_string(),
    }
}

pub fn save_local_rules(
    portable_root: &Path,
    rules: &ProtectionRuleSet,
) -> Result<ProtectionState, String> {
    let local_path: PathBuf = portable_root.join(LOCAL_RULES_FILENAME);
    let sanitized = ProtectionRuleSet {
        do_not_delete: sanitize_list(&rules.do_not_delete),
        do_not_modify: sanitize_list(&rules.do_not_modify),
    };

    let json = serde_json::to_string_pretty(&sanitized)
        .map_err(|e| format!("Błąd serializacji reguł ochrony: {}", e))?;
    let tmp = portable_root.join(format!(".{}.tmp", LOCAL_RULES_FILENAME));
    fs::write(&tmp, json).map_err(|e| format!("Błąd zapisu pliku tymczasowego: {}", e))?;
    if local_path.exists() {
        let _ = fs::remove_file(&local_path);
    }
    fs::rename(&tmp, &local_path)
        .map_err(|e| format!("Błąd zapisu protection_rules.local.json: {}", e))?;

    Ok(ensure_protection_files(portable_root))
}

fn sanitize_list(list: &[String]) -> Vec<String> {
    let mut out = Vec::new();
    for item in list {
        let clean = item.trim().replace('\\', "/").trim_start_matches('/').to_string();
        if !clean.is_empty() && !out.contains(&clean) {
            out.push(clean);
        }
    }
    out
}

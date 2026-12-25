use crate::models::{ProtectionRuleSet, ProtectionState};
use globset::{GlobBuilder, GlobSet, GlobSetBuilder};
use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};

pub const CURRENT_RULES_VERSION: u32 = 4;
pub const LOCAL_RULES_FILENAME: &str = "protection_rules.local.json";
pub const BARBEL_MODS_PROTECTION_PATTERNS: [&str; 2] = ["mods/xxxotsrc.lua", "mods/barbel_mods/**"];

/// Built-in ("Podstawowe") OTClient player-data protection defaults.
/// Stored directly in `protection_rules.local.json` so the player can freely edit,
/// toggle, or remove any rule. `do_not_modify` automatically implies `do_not_delete`.
/// Notice: `*.exe` is intentionally NOT in `do_not_modify` so Windows clients always receive
/// official `.exe` updates from the server admin.
pub fn builtin_default_rules() -> ProtectionRuleSet {
    ProtectionRuleSet {
        version: CURRENT_RULES_VERSION,
        do_not_modify: vec![
            "config.otml".to_string(),
            "config.ini".to_string(),
            "hotkeys/**".to_string(),
            "characterdata/**".to_string(),
            "minimap/**".to_string(),
            "**/*.otmm".to_string(),
            "**/*.otcm".to_string(),
            "**/*lootlist*".to_string(),
            "mods/xxxotsrc.lua".to_string(),
            "mods/barbel_mods/**".to_string(),
            "data/images/clienticon.png".to_string(),
        ],
        do_not_delete: vec![
            "mods/**".to_string(),
            "screenshots/**".to_string(),
            LOCAL_RULES_FILENAME.to_string(),
            "launcher_settings.json".to_string(),
        ],
    }
}

pub struct ProtectionMatcher {
    do_not_modify: GlobSet,
    do_not_delete: GlobSet,
}

impl ProtectionMatcher {
    /// Compiles protection rules strictly from the user's `protection_rules.local.json`
    /// so deleting any "Podstawowe" rule in Settings genuinely stops protecting that path.
    pub fn compile(local: &ProtectionRuleSet) -> Self {
        let mut modify_builder = GlobSetBuilder::new();
        let mut delete_builder = GlobSetBuilder::new();

        for pat in &local.do_not_modify {
            add_pattern(&mut modify_builder, pat);
        }

        // Anything protected from modification is also protected from deletion
        for pat in local.do_not_delete.iter().chain(local.do_not_modify.iter()) {
            add_pattern(&mut delete_builder, pat);
        }

        // Minimal self-protection so the launcher's own rules file is never wiped during cleanup
        add_pattern(&mut delete_builder, LOCAL_RULES_FILENAME);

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


fn is_barbel_mods_pattern(pattern: &str) -> bool {
    let key = normalize_pattern(pattern).to_ascii_lowercase();
    key == "mods/xxxotsrc.lua"
        || key == "mods/barbel_mods"
        || key == "mods/barbel_mods/**"
}

pub fn has_barbel_mods_protection_rules(rules: &ProtectionRuleSet) -> bool {
    rules
        .do_not_modify
        .iter()
        .chain(rules.do_not_delete.iter())
        .any(|p| is_barbel_mods_pattern(p))
}

fn sanitize_rule_set(rules: &ProtectionRuleSet) -> ProtectionRuleSet {
    let mut seen_mod = HashSet::new();
    let mut do_not_modify = Vec::new();
    for item in &rules.do_not_modify {
        let clean = normalize_pattern(item);
        if clean.is_empty() {
            continue;
        }
        let key = clean.to_lowercase();
        if seen_mod.insert(key) {
            do_not_modify.push(clean);
        }
    }

    let mut seen_del = HashSet::new();
    let mut do_not_delete = Vec::new();
    for item in &rules.do_not_delete {
        let clean = normalize_pattern(item);
        if clean.is_empty() {
            continue;
        }
        let key = clean.to_lowercase();
        if !seen_mod.contains(&key) && seen_del.insert(key) {
            do_not_delete.push(clean);
        }
    }

    ProtectionRuleSet {
        version: CURRENT_RULES_VERSION,
        do_not_delete,
        do_not_modify,
    }
}

fn merge_with_defaults(legacy: &ProtectionRuleSet, defaults: &ProtectionRuleSet) -> ProtectionRuleSet {
    let mut combined = ProtectionRuleSet {
        version: CURRENT_RULES_VERSION,
        do_not_modify: legacy.do_not_modify.clone(),
        do_not_delete: legacy.do_not_delete.clone(),
    };
    combined.do_not_modify.extend(defaults.do_not_modify.iter().cloned());
    combined.do_not_delete.extend(defaults.do_not_delete.iter().cloned());
    sanitize_rule_set(&combined)
}

fn write_local_atomic(portable_root: &Path, rules: &ProtectionRuleSet) -> Result<(), String> {
    let local_path: PathBuf = portable_root.join(LOCAL_RULES_FILENAME);
    let json = serde_json::to_string_pretty(rules)
        .map_err(|e| format!("Błąd serializacji reguł ochrony: {}", e))?;
    crate::updater::atomic_write_file_windows(&local_path, json.as_bytes())
        .map_err(|e| format!("Błąd zapisu protection_rules.local.json: {}", e))
}

pub fn ensure_protection_files(portable_root: &Path) -> ProtectionState {
    let local_path = portable_root.join(LOCAL_RULES_FILENAME);
    let defaults = builtin_default_rules();

    let local = if local_path.exists() {
        match fs::read_to_string(&local_path)
            .ok()
            .and_then(|s| serde_json::from_str::<ProtectionRuleSet>(&s).ok())
        {
            Some(loaded) if loaded.version >= CURRENT_RULES_VERSION => {
                let sanitized = sanitize_rule_set(&loaded);
                if sanitized.do_not_modify != loaded.do_not_modify
                    || sanitized.do_not_delete != loaded.do_not_delete
                {
                    let _ = write_local_atomic(portable_root, &sanitized);
                }
                sanitized
            }
            Some(legacy) => {
                // Migrate legacy v0/v1/v2/v3 file to v4 and add missing defaults
                let migrated = merge_with_defaults(&legacy, &defaults);
                let _ = write_local_atomic(portable_root, &migrated);
                migrated
            }
            None => {
                let seeded = defaults.clone();
                let _ = write_local_atomic(portable_root, &seeded);
                seeded
            }
        }
    } else {
        let seeded = defaults.clone();
        let _ = write_local_atomic(portable_root, &seeded);
        seeded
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
    let sanitized = sanitize_rule_set(rules);
    write_local_atomic(portable_root, &sanitized)?;
    Ok(ensure_protection_files(portable_root))
}

pub fn ensure_barbel_mods_protection_rules(portable_root: &Path) -> Result<ProtectionState, String> {
    let mut rules = ensure_protection_files(portable_root).local;
    for pat in BARBEL_MODS_PROTECTION_PATTERNS {
        rules.do_not_modify.push(pat.to_string());
    }
    save_local_rules(portable_root, &rules)
}

pub fn remove_barbel_mods_protection_rules(portable_root: &Path) -> Result<ProtectionState, String> {
    let mut rules = ensure_protection_files(portable_root).local;
    rules.do_not_modify.retain(|p| !is_barbel_mods_pattern(p));
    rules.do_not_delete.retain(|p| !is_barbel_mods_pattern(p));
    save_local_rules(portable_root, &rules)
}

fn normalize_pattern(raw: &str) -> String {
    let mut s = raw.trim().replace('\\', "/");
    while let Some(rest) = s.strip_prefix("./") {
        s = rest.to_string();
    }
    while let Some(rest) = s.strip_prefix('/') {
        s = rest.to_string();
    }
    while let Some(rest) = s.strip_suffix('/') {
        s = rest.to_string();
    }
    s
}

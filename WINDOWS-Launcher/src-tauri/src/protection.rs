use crate::models::{ProtectionRuleSet, ProtectionState};
use globset::{GlobBuilder, GlobSet, GlobSetBuilder};
use std::collections::HashSet;
use std::fs;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::time::Duration;

pub const CURRENT_RULES_VERSION: u32 = 4;
pub const LOCAL_RULES_FILENAME: &str = "protection_rules.local.json";
pub const INVALID_RULES_BACKUP_PREFIX: &str = "protection_rules.local.json.invalid";
const RULES_READ_ATTEMPTS: usize = 4;
const RULES_READ_RETRY_MS: u64 = 100;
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
    /// Ścieżki (małymi literami) wyjęte spod ochrony na czas jednej operacji naprawy.
    unprotected: HashSet<String>,
}

impl ProtectionMatcher {
    /// Compiles protection rules strictly from the user's `protection_rules.local.json`
    /// so deleting any "Podstawowe" rule in Settings genuinely stops protecting that path.
    /// Any rule that cannot be compiled is an error: silently skipping it would leave a file
    /// unprotected while the player believes it is safe.
    pub fn compile(local: &ProtectionRuleSet) -> Result<Self, String> {
        let mut modify_builder = GlobSetBuilder::new();
        let mut delete_builder = GlobSetBuilder::new();

        for pat in &local.do_not_modify {
            add_pattern(&mut modify_builder, pat)?;
        }

        // Anything protected from modification is also protected from deletion
        for pat in local.do_not_delete.iter().chain(local.do_not_modify.iter()) {
            add_pattern(&mut delete_builder, pat)?;
        }

        // Minimal self-protection so the launcher's own rules file is never wiped during cleanup
        add_pattern(&mut delete_builder, LOCAL_RULES_FILENAME)?;

        let build = |builder: GlobSetBuilder| {
            builder
                .build()
                .map_err(|e| format!("Nie można przygotować reguł ochrony plików: {}", e))
        };
        Ok(Self {
            do_not_modify: build(modify_builder)?,
            do_not_delete: build(delete_builder)?,
            unprotected: HashSet::new(),
        })
    }

    /// Zwraca kopię reguł, w której wskazany plik może zostać nadpisany lub usunięty.
    pub fn without_protection_for(&self, rel_path: &str) -> Self {
        let mut unprotected = self.unprotected.clone();
        unprotected.insert(normalize_rel(rel_path).to_lowercase());
        Self {
            do_not_modify: self.do_not_modify.clone(),
            do_not_delete: self.do_not_delete.clone(),
            unprotected,
        }
    }

    fn is_unprotected(&self, normalized: &str) -> bool {
        !self.unprotected.is_empty() && self.unprotected.contains(&normalized.to_lowercase())
    }

    /// Returns true when the updater must NOT overwrite this relative path (because it already exists
    /// locally and matches a `do_not_modify` rule).
    pub fn should_skip_modify(&self, rel_path: &str, exists_locally: bool) -> bool {
        if !exists_locally {
            return false;
        }
        let normalized = normalize_rel(rel_path);
        !self.is_unprotected(&normalized) && self.do_not_modify.is_match(&normalized)
    }

    /// Returns true when cleanup must NOT delete this extra file even though it is absent from
    /// the server's `.files.gz` manifest.
    pub fn should_skip_delete(&self, rel_path: &str) -> bool {
        let normalized = normalize_rel(rel_path);
        !self.is_unprotected(&normalized) && self.do_not_delete.is_match(&normalized)
    }
}

fn normalize_rel(raw: &str) -> String {
    raw.replace('\\', "/").trim_start_matches('/').to_string()
}

/// Zamienia nawiasy `[ ] { }` na ich dosłowne odpowiedniki; `*` i `?` zostają wzorcami.
fn escape_brackets(pattern: &str) -> String {
    let mut out = String::with_capacity(pattern.len() + 8);
    for c in pattern.chars() {
        match c {
            '[' | ']' | '{' | '}' => {
                out.push('[');
                out.push(c);
                out.push(']');
            }
            _ => out.push(c),
        }
    }
    out
}

fn add_pattern(builder: &mut GlobSetBuilder, raw: &str) -> Result<(), String> {
    let cleaned = raw.trim().replace('\\', "/");
    let trimmed = cleaned.trim_start_matches('/').trim_end_matches('/');
    if trimmed.is_empty() {
        return Ok(());
    }

    // Nazwy z nawiasami (np. `mods/[PL] mod`) chronimy dosłownie, a dodatkowo jako wzorzec,
    // jeżeli jest poprawny.
    let mut variants = vec![escape_brackets(trimmed)];
    if variants[0] != trimmed {
        variants.push(trimmed.to_string());
    }

    for (idx, variant) in variants.iter().enumerate() {
        let mut globs = vec![variant.clone()];
        // If the user enters a plain folder path like `mods/xxx_qol`, also match all files inside it
        if !trimmed.contains('*') && !trimmed.contains('?') {
            globs.push(format!("{}/**", variant));
        }
        for pattern in globs {
            match GlobBuilder::new(&pattern).case_insensitive(true).build() {
                Ok(g) => {
                    builder.add(g);
                }
                Err(_) if idx > 0 => {}
                Err(e) => {
                    return Err(format!("Nieprawidłowa reguła ochrony „{}”: {}", raw.trim(), e));
                }
            }
        }
    }
    Ok(())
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

/// Czyta plik reguł. `Ok(None)` oznacza brak pliku; błąd odczytu lub składni nigdy nie jest
/// traktowany jak brak pliku, żeby nie nadpisać własnych reguł użytkownika.
fn read_local_rules(local_path: &Path) -> Result<Option<ProtectionRuleSet>, String> {
    let mut attempt = 1;
    let bytes = loop {
        match fs::read(local_path) {
            Ok(bytes) => break bytes,
            Err(e) if e.kind() == ErrorKind::NotFound => return Ok(None),
            Err(_) if attempt < RULES_READ_ATTEMPTS => {
                attempt += 1;
                std::thread::sleep(Duration::from_millis(RULES_READ_RETRY_MS));
            }
            Err(e) => {
                return Err(format!(
                    "Nie można odczytać pliku {}: {}. Zamknij program, który go używa, i spróbuj ponownie.",
                    LOCAL_RULES_FILENAME, e
                ));
            }
        }
    };

    let content = bytes.strip_prefix(b"\xEF\xBB\xBF").unwrap_or(&bytes);
    let rules = serde_json::from_slice::<ProtectionRuleSet>(content).map_err(|e| {
        format!(
            "Błąd w pliku {} (linia {}, kolumna {}): {}. Popraw plik — do tego czasu aktualizacje gry są wstrzymane, a plik nie zostanie zmieniony.",
            LOCAL_RULES_FILENAME,
            e.line(),
            e.column(),
            e
        )
    })?;
    ProtectionMatcher::compile(&rules)?;
    Ok(Some(rules))
}

pub fn ensure_protection_files(portable_root: &Path) -> ProtectionState {
    let local_path = portable_root.join(LOCAL_RULES_FILENAME);
    let defaults = builtin_default_rules();
    let mut load_error = None;

    let local = match read_local_rules(&local_path) {
        Ok(Some(loaded)) if loaded.version >= CURRENT_RULES_VERSION => {
            let sanitized = sanitize_rule_set(&loaded);
            if sanitized.do_not_modify != loaded.do_not_modify
                || sanitized.do_not_delete != loaded.do_not_delete
            {
                let _ = write_local_atomic(portable_root, &sanitized);
            }
            sanitized
        }
        Ok(Some(legacy)) => {
            // Migrate legacy v0/v1/v2/v3 file to v4 and add missing defaults
            let migrated = merge_with_defaults(&legacy, &defaults);
            let _ = write_local_atomic(portable_root, &migrated);
            migrated
        }
        Ok(None) => {
            let _ = write_local_atomic(portable_root, &defaults);
            defaults.clone()
        }
        Err(err) => {
            load_error = Some(err);
            defaults.clone()
        }
    };

    ProtectionState {
        defaults,
        local,
        local_file_path: local_path.to_string_lossy().to_string(),
        portable_root: portable_root.to_string_lossy().to_string(),
        load_error,
    }
}

fn load_valid_rules(portable_root: &Path) -> Result<ProtectionRuleSet, String> {
    let state = ensure_protection_files(portable_root);
    match state.load_error {
        Some(err) => Err(err),
        None => Ok(state.local),
    }
}

/// Zapisuje reguły ustawione przez użytkownika w oknie launchera. Jeżeli obecny plik jest
/// uszkodzony, najpierw odkłada jego kopię obok (`.invalid-<czas>`).
pub fn save_local_rules(
    portable_root: &Path,
    rules: &ProtectionRuleSet,
) -> Result<ProtectionState, String> {
    let sanitized = sanitize_rule_set(rules);
    ProtectionMatcher::compile(&sanitized)?;

    let local_path = portable_root.join(LOCAL_RULES_FILENAME);
    if read_local_rules(&local_path).is_err() {
        let backup = portable_root.join(format!(
            "{}-{}",
            INVALID_RULES_BACKUP_PREFIX,
            chrono::Local::now().format("%Y%m%d-%H%M%S-%3f")
        ));
        fs::copy(&local_path, &backup).map_err(|e| {
            format!("Nie można zrobić kopii uszkodzonego pliku reguł ochrony: {}", e)
        })?;
    }

    write_local_atomic(portable_root, &sanitized)?;
    Ok(ensure_protection_files(portable_root))
}

pub fn ensure_barbel_mods_protection_rules(portable_root: &Path) -> Result<ProtectionState, String> {
    let mut rules = load_valid_rules(portable_root)?;
    for pat in BARBEL_MODS_PROTECTION_PATTERNS {
        rules.do_not_modify.push(pat.to_string());
    }
    save_local_rules(portable_root, &rules)
}

pub fn remove_barbel_mods_protection_rules(portable_root: &Path) -> Result<ProtectionState, String> {
    let mut rules = load_valid_rules(portable_root)?;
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

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_root() -> PathBuf {
        let dir = std::env::temp_dir().join(format!("xxxots_rules_{}", uuid::Uuid::new_v4()));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn rules(do_not_modify: &[&str]) -> ProtectionRuleSet {
        ProtectionRuleSet {
            version: CURRENT_RULES_VERSION,
            do_not_modify: do_not_modify.iter().map(|s| s.to_string()).collect(),
            do_not_delete: Vec::new(),
        }
    }

    #[test]
    fn broken_rules_file_is_never_overwritten_automatically() {
        let root = temp_root();
        let path = root.join(LOCAL_RULES_FILENAME);
        let broken = "{\n  \"version\": 4,\n  \"doNotModify\": [\"mods/moj.lua\",],\n  \"doNotDelete\": []\n}";
        fs::write(&path, broken).unwrap();

        let state = ensure_protection_files(&root);
        assert!(state.load_error.as_deref().unwrap().contains("linia 3"));
        assert!(ensure_barbel_mods_protection_rules(&root).is_err());
        assert!(remove_barbel_mods_protection_rules(&root).is_err());
        assert_eq!(fs::read_to_string(&path).unwrap(), broken);

        let saved = save_local_rules(&root, &rules(&["config.otml"])).unwrap();
        assert!(saved.load_error.is_none());
        let backup = fs::read_dir(&root)
            .unwrap()
            .flatten()
            .find(|e| e.file_name().to_string_lossy().starts_with(INVALID_RULES_BACKUP_PREFIX))
            .expect("brak kopii uszkodzonego pliku");
        assert_eq!(fs::read_to_string(backup.path()).unwrap(), broken);
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn rules_file_with_bom_keeps_custom_rules() {
        let root = temp_root();
        let path = root.join(LOCAL_RULES_FILENAME);
        fs::write(
            &path,
            "\u{FEFF}{\"version\":4,\"doNotModify\":[\"mods/moj.lua\"],\"doNotDelete\":[]}",
        )
        .unwrap();
        let state = ensure_protection_files(&root);
        assert!(state.load_error.is_none());
        assert_eq!(state.local.do_not_modify, vec!["mods/moj.lua"]);
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn missing_rules_file_is_seeded_with_defaults() {
        let root = temp_root();
        let state = ensure_protection_files(&root);
        assert!(state.load_error.is_none());
        assert!(root.join(LOCAL_RULES_FILENAME).is_file());
        assert_eq!(state.local.do_not_modify, state.defaults.do_not_modify);
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn bracketed_names_are_protected_literally() {
        let m = ProtectionMatcher::compile(&rules(&[
            "mods/[PL] mod",
            "data/{stare}/**",
            "mods/zepsuty[1.lua",
            "data/plik[12].png",
        ]))
        .unwrap();
        assert!(m.should_skip_modify("mods/[PL] mod/init.lua", true));
        assert!(m.should_skip_modify("data/{stare}/a.png", true));
        assert!(m.should_skip_modify("mods/zepsuty[1.lua", true));
        assert!(m.should_skip_modify("data/plik[12].png", true));
        assert!(m.should_skip_modify("data/plik1.png", true));
        assert!(!m.should_skip_modify("mods/P/init.lua", true));
    }

    #[test]
    fn repair_can_lift_protection_from_single_file() {
        let m = ProtectionMatcher::compile(&builtin_default_rules()).unwrap();
        let lifted = m.without_protection_for("mods/xxxotsrc.lua");
        assert!(m.should_skip_delete("mods/xxxotsrc.lua"));
        assert!(!lifted.should_skip_delete("mods/xxxotsrc.lua"));
        assert!(!lifted.should_skip_modify("mods/XXXOTSRC.lua", true));
        assert!(lifted.should_skip_modify("mods/barbel_mods/loader.lua", true));
    }
}

use crate::model::{Flavor, MarketSelection};
use directories::{BaseDirs, ProjectDirs};
use serde::{Deserialize, Serialize};
use std::fs::{self, File};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

use anyhow::{anyhow, Context};

static TMP_COUNTER: AtomicU64 = AtomicU64::new(0);

const LEGACY_STUB: &str = "\
-- Stub: populated out-of-game by SellThat Companion (`companion/`).
-- Keep this empty stub committed so fresh clones load cleanly without external data.
local _, ns = ...
ns.OutsideData = ns.OutsideData or nil
";

/// Writes `content` atomically to `dest` via a unique sibling temp file (`write_all` + `sync_all` + `rename`),
/// retrying briefly on Windows file-lock contention and cleaning up the temp file on error.
pub fn write_bytes_atomic(dest: &Path, content: &[u8]) -> std::io::Result<()> {
    let parent = dest
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or_else(|| Path::new("."));
    fs::create_dir_all(parent)?;
    let fname = dest
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("output");
    let pid = std::process::id();
    let seq = TMP_COUNTER.fetch_add(1, Ordering::Relaxed);
    let tmp = parent.join(format!(".{fname}.{pid}.{seq}.tmp"));

    let write_res = (|| -> std::io::Result<()> {
        let mut f = File::create(&tmp)?;
        f.write_all(content)?;
        if let Err(e) = f.sync_all() {
            // Network/FUSE mounts (e.g. macOS SMB/SSHFS) return ENOTSUP (45/95) or EINVAL (22) on fsync/F_FULLFSYNC.
            let ignorable = matches!(
                e.kind(),
                std::io::ErrorKind::Unsupported | std::io::ErrorKind::InvalidInput
            ) || matches!(e.raw_os_error(), Some(45) | Some(22) | Some(95));
            if !ignorable {
                return Err(e);
            }
        }
        Ok(())
    })();
    if let Err(e) = write_res {
        let _ = fs::remove_file(&tmp);
        return Err(e);
    }

    let mut last_err = None;
    for attempt in 0..4 {
        match fs::rename(&tmp, dest) {
            Ok(()) => return Ok(()),
            Err(e) => {
                #[cfg(windows)]
                if dest.exists() {
                    let _ = fs::remove_file(dest);
                }
                last_err = Some(e);
                if attempt < 3 {
                    std::thread::sleep(std::time::Duration::from_millis(40 * (attempt + 1)));
                }
            }
        }
    }
    let _ = fs::remove_file(&tmp);
    Err(last_err.unwrap_or_else(|| std::io::Error::other("atomic rename failed")))
}

fn default_auto_sync_interval_mins() -> u64 {
    60
}

/// Persistent companion app configuration saved in the OS-standard config directory.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AppConfig {
    pub market: MarketSelection,
    /// Additional market profiles synced alongside the primary market for alts on other realms/factions.
    #[serde(default)]
    pub extra_markets: Vec<MarketSelection>,
    pub output_path: PathBuf,
    /// Optional path to `WTF/Account/<ACCOUNT>/SavedVariables/SellThat.lua` for Finance export.
    #[serde(default)]
    pub saved_vars_path: Option<PathBuf>,
    /// From the old auto-sync. Only the first value for the background refresh.
    #[serde(default = "default_auto_sync_interval_mins")]
    pub auto_sync_interval_mins: u64,
    /// The theme of the window. Empty or unknown shows the default look.
    #[serde(default)]
    pub theme: String,
}

impl AppConfig {
    /// Returns the primary market followed by any unique additional market profiles.
    pub fn all_markets(&self) -> Vec<MarketSelection> {
        let mut out = vec![self.market.clone()];
        let mut seen = std::collections::HashSet::new();
        seen.insert(self.market.market_key());
        for m in &self.extra_markets {
            if seen.insert(m.market_key()) {
                out.push(m.clone());
            }
        }
        out
    }
}

impl Default for AppConfig {
    fn default() -> Self {
        let market = MarketSelection::default();
        let output_path = detect_default_output(market.flavor);
        let saved_vars_path = detect_default_saved_vars(&output_path, market.flavor);
        Self {
            market,
            extra_markets: Vec::new(),
            output_path,
            saved_vars_path,
            auto_sync_interval_mins: default_auto_sync_interval_mins(),
            theme: String::new(),
        }
    }
}

pub fn config_file_path() -> Option<PathBuf> {
    ProjectDirs::from("com", "NullStatBonus", "SellThatCompanion")
        .map(|d| d.config_dir().join("config.json"))
}

/// Migrates legacy `.../SellThat/Data/OutsidePrices.lua` paths to the sibling `SellThat_Data/OutsidePrices.lua` addon
/// so updating `SellThat/` never overwrites Companion data.
pub fn migrate_legacy_output_path(path: &Path) -> PathBuf {
    let is_outside = path
        .file_name()
        .and_then(|n| n.to_str())
        .map(|n| n.eq_ignore_ascii_case("OutsidePrices.lua"))
        .unwrap_or(false);
    if !is_outside {
        return path.to_path_buf();
    }
    if let Some(data_dir) = path.parent() {
        let is_data = data_dir
            .file_name()
            .and_then(|n| n.to_str())
            .map(|n| n.eq_ignore_ascii_case("Data"))
            .unwrap_or(false);
        if is_data {
            if let Some(sellthat_dir) = data_dir.parent() {
                let is_sellthat = sellthat_dir
                    .file_name()
                    .and_then(|n| n.to_str())
                    .map(|n| n.eq_ignore_ascii_case("SellThat"))
                    .unwrap_or(false);
                if is_sellthat {
                    if let Some(addons_dir) = sellthat_dir.parent() {
                        return addons_dir.join("SellThat_Data").join("OutsidePrices.lua");
                    }
                }
            }
        }
    }
    path.to_path_buf()
}

pub fn load_config() -> AppConfig {
    let Some(path) = config_file_path() else {
        return AppConfig::default();
    };
    let mut cfg: AppConfig = fs::read_to_string(path)
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok())
        .unwrap_or_default();
    let migrated = migrate_legacy_output_path(&cfg.output_path);
    if migrated != cfg.output_path {
        cleanup_legacy_outside_prices(&cfg.output_path);
        cfg.output_path = migrated;
    }
    cfg
}

/// If an old Companion version wrote `_G.SellThat_OutsideData` into `SellThat/Data/OutsidePrices.lua`,
/// restore the empty stub so stale legacy data cannot clobber `SellThat_Data/OutsidePrices.lua`.
pub fn cleanup_legacy_outside_prices(legacy_path: &Path) {
    if !legacy_path.is_file() {
        return;
    }
    if let Ok(existing) = fs::read_to_string(legacy_path) {
        if existing.contains("SellThat_OutsideData") {
            let _ = write_bytes_atomic(legacy_path, LEGACY_STUB.as_bytes());
        }
    }
}

/// Checks the game folder for `dest` before a sync makes its first request.
pub fn check_addons_folder(dest: &Path) -> anyhow::Result<()> {
    find_game_folder(dest).map_err(|e| anyhow!("{e}. No request was sent"))
}

/// Checks that the folder for `dest` is there and, for `SellThat_Data`, that SellThat is installed next to it.
/// Old Companion files can stay in the mount folder of a drive that is not connected. Creates nothing.
pub fn find_game_folder(dest: &Path) -> anyhow::Result<()> {
    let mut folder = dest.parent().unwrap_or(Path::new("."));
    let data_addon = folder.file_name().is_some_and(|n| n.eq_ignore_ascii_case("SellThat_Data"));
    if data_addon {
        folder = folder.parent().unwrap_or(Path::new("."));
    }
    if folder.as_os_str().is_empty() {
        folder = Path::new(".");
    }
    match fs::read_dir(folder) {
        Ok(_) if data_addon && !["SellThat_Vanilla.toc", "SellThat_Camelot.toc"].iter().any(|toc| folder.join("SellThat").join(toc).is_file()) => Err(anyhow!(
            "SellThat is not installed in {}. Connect the drive with the game, install SellThat there, or choose the folder again", folder.display()
        )),
        Ok(_) => Ok(()),
        Err(e) if e.kind() == std::io::ErrorKind::PermissionDenied => Err(anyhow!(
            "The Companion has no permission to open {}. Allow it in the privacy settings of your computer", folder.display()
        )),
        Err(e) => Err(anyhow!("The AddOns folder {} cannot be found ({e}). Connect the drive with the game, or choose the folder again", folder.display())),
    }
}

/// Reads a state file. A missing file is the default.
pub fn read_state<T: Default + serde::de::DeserializeOwned>(path: &Path) -> anyhow::Result<T> {
    match fs::read_to_string(path) {
        Ok(s) => serde_json::from_str(&s).with_context(|| format!("{} is damaged. Delete it and set it up again", path.display())),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(T::default()),
        Err(e) => Err(e).with_context(|| format!("read {}", path.display())),
    }
}

/// Changes a state file while no other Companion process can.
pub fn update_state<T: Default + Serialize + serde::de::DeserializeOwned>(path: &Path, change: impl FnOnce(&mut T) -> anyhow::Result<()>) -> anyhow::Result<()> {
    if let Some(dir) = path.parent() {
        fs::create_dir_all(dir).with_context(|| format!("create {}", dir.display()))?;
    }
    let lock_path = path.with_extension("lock");
    let lock = File::create(&lock_path).with_context(|| format!("open {}", lock_path.display()))?;
    lock.lock().with_context(|| format!("lock {}", lock_path.display()))?;
    let mut state = read_state(path)?;
    change(&mut state)?;
    write_bytes_atomic(path, &serde_json::to_vec_pretty(&state)?).with_context(|| format!("write {}", path.display()))
}

pub fn save_config(cfg: &AppConfig) {
    let Some(path) = config_file_path() else {
        return;
    };
    if let Ok(json) = serde_json::to_string_pretty(cfg) {
        let _ = write_bytes_atomic(&path, json.as_bytes());
    }
}

/// Adjusts an output path when switching between `_forever_` and `_classic_era_`,
/// or falls back to `detect_default_output(new_flavor)` when pointing into the other flavor's folder.
pub fn switch_output_flavor(path: &Path, new_flavor: Flavor) -> PathBuf {
    let (from_dir, to_dir) = match new_flavor {
        Flavor::Forever => ("_classic_era_", "_forever_"),
        Flavor::ClassicEra => ("_forever_", "_classic_era_"),
    };
    let mut swapped = PathBuf::new();
    let mut found = false;
    for comp in path.components() {
        if comp.as_os_str().to_str() == Some(from_dir) {
            swapped.push(to_dir);
            found = true;
        } else {
            swapped.push(comp.as_os_str());
        }
    }
    if found {
        return swapped;
    }
    path.to_path_buf()
}

/// Resolves a user-supplied output path: if it's a WoW root, AddOns folder, or SellThat addon directory,
/// resolves to the sibling `SellThat_Data/OutsidePrices.lua` addon so SellThat updates never wipe Companion data.
pub fn resolve_output_path(path: &Path, flavor: Flavor) -> PathBuf {
    if path
        .extension()
        .and_then(|e| e.to_str())
        .map(|e| e.eq_ignore_ascii_case("lua"))
        .unwrap_or(false)
    {
        let migrated = migrate_legacy_output_path(path);
        if migrated != path {
            cleanup_legacy_outside_prices(path);
        }
        return migrated;
    }
    let flavor_dir = match flavor {
        Flavor::Forever => "_forever_",
        Flavor::ClassicEra => "_classic_era_",
    };
    let wow_addons = path.join(flavor_dir).join("Interface").join("AddOns");
    if wow_addons.exists() {
        return wow_addons.join("SellThat_Data").join("OutsidePrices.lua");
    }
    let addons_nested = path.join("Interface").join("AddOns");
    if addons_nested.exists() {
        return addons_nested.join("SellThat_Data").join("OutsidePrices.lua");
    }
    if path.join("SellThat_Vanilla.toc").exists() || path.join("SellThat_Camelot.toc").exists() {
        if let Some(parent) = path.parent() {
            return parent.join("SellThat_Data").join("OutsidePrices.lua");
        }
        return path.join("Data").join("OutsidePrices.lua");
    }
    if path.join("SellThat").join("SellThat_Vanilla.toc").exists()
        || path.join("SellThat").join("SellThat_Camelot.toc").exists()
    {
        return path.join("SellThat_Data").join("OutsidePrices.lua");
    }
    path.join("OutsidePrices.lua")
}

fn common_wow_roots() -> Vec<PathBuf> {
    let mut roots = Vec::new();
    if let Some(base) = BaseDirs::new() {
        let h = base.home_dir();
        roots.push(h.join("mnt").join("wow"));
        roots.push(h.join("Games").join("World of Warcraft"));
    } else if let Ok(home) = std::env::var("HOME") {
        roots.push(PathBuf::from(home).join("mnt").join("wow"));
    }
    roots.push(PathBuf::from("/Applications/World of Warcraft"));
    for env_key in ["PROGRAMFILES(X86)", "PROGRAMFILES"] {
        if let Ok(pf) = std::env::var(env_key) {
            roots.push(PathBuf::from(pf).join("World of Warcraft"));
        }
    }
    roots.push(PathBuf::from(r"C:\Program Files (x86)\World of Warcraft"));
    roots.push(PathBuf::from(r"C:\Program Files\World of Warcraft"));
    roots
}

/// Auto-detects the most likely `Interface/AddOns/SellThat_Data/OutsidePrices.lua` destination across macOS, Windows, and Linux.
pub fn detect_default_output(flavor: Flavor) -> PathBuf {
    let flavor_dir = match flavor {
        Flavor::Forever => "_forever_",
        Flavor::ClassicEra => "_classic_era_",
    };
    let mut candidates: Vec<PathBuf> = Vec::new();
    for root in common_wow_roots() {
        candidates.push(
            root.join(flavor_dir)
                .join("Interface")
                .join("AddOns")
                .join("SellThat_Data")
                .join("OutsidePrices.lua"),
        );
    }
    if let Ok(cwd) = std::env::current_dir() {
        if cwd.join("SellThat").exists() {
            candidates.push(cwd.join("SellThat_Data").join("OutsidePrices.lua"));
        }
        if let Some(parent) = cwd.parent() {
            if parent.join("SellThat").exists() {
                candidates.push(parent.join("SellThat_Data").join("OutsidePrices.lua"));
            }
        }
    }

    for c in &candidates {
        if let Some(addons_dir) = c.parent().and_then(|d| d.parent()) {
            if addons_dir.join("SellThat").exists() || addons_dir.join("SellThat_Data").exists() {
                return c.clone();
            }
        }
    }

    PathBuf::from("SellThat_Data/OutsidePrices.lua")
}

/// Auto-detects `WTF/Account/<ACCOUNT>/SavedVariables/SellThat.lua` by inspecting the flavor root
/// derived from `output_path` or common World of Warcraft installation folders, preferring the most recently modified file.
pub fn detect_default_saved_vars(output_path: &Path, flavor: Flavor) -> Option<PathBuf> {
    let flavor_dir = match flavor {
        Flavor::Forever => "_forever_",
        Flavor::ClassicEra => "_classic_era_",
    };
    let mut flavor_roots: Vec<PathBuf> = Vec::new();
    for ancestor in output_path.ancestors() {
        if ancestor.join("WTF").is_dir() {
            flavor_roots.push(ancestor.to_path_buf());
            break;
        }
    }
    for root in common_wow_roots() {
        flavor_roots.push(root.join(flavor_dir));
    }

    let mut best: Option<(Option<std::time::SystemTime>, PathBuf)> = None;
    for root in flavor_roots {
        let acct_dir = root.join("WTF").join("Account");
        let Ok(entries) = fs::read_dir(&acct_dir) else {
            continue;
        };
        let mut accounts: Vec<PathBuf> = entries
            .filter_map(|e| e.ok().map(|e| e.path()))
            .filter(|p| p.is_dir())
            .collect();
        accounts.sort();
        for acct in accounts {
            let sv = acct.join("SavedVariables").join("SellThat.lua");
            if sv.is_file() {
                let mtime = fs::metadata(&sv).ok().and_then(|m| m.modified().ok());
                let replace = match &best {
                    None => true,
                    Some((best_mtime, _)) => mtime > *best_mtime,
                };
                if replace {
                    best = Some((mtime, sv));
                }
            }
        }
        if best.is_some() {
            break;
        }
    }
    best.map(|(_, p)| p)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn config_with_keys_from_an_older_companion_still_loads() {
        let json = r#"{"market":{"flavor":"classic-era","region":"us","ruleset":"pve","realm":"Whitemane","faction":"horde"},
            "output_path":"OutsidePrices.lua","enable_old_source":false,"enable_retired_source":true,
            "retired_source_consent":true,"retired_source_limit":25,"retired_source_client_id":"example",
            "auto_sync_enabled":true,"close_to_background":true}"#;
        let cfg: AppConfig = serde_json::from_str(json).expect("old config");
        assert_eq!(cfg.market.flavor, Flavor::ClassicEra);
        assert_eq!(cfg.auto_sync_interval_mins, 60);
    }

    #[test]
    fn a_missing_game_folder_is_named_and_not_created() {
        let root = std::env::temp_dir().join(format!("sellthat-folder-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        let addons = root.join("AddOns");
        for dest in [addons.join("SellThat_Data/OutsidePrices.lua"), addons.join("OutsidePrices.lua")] {
            let e = check_addons_folder(&dest).unwrap_err().to_string();
            assert!(e.contains(&addons.display().to_string()) && e.contains("cannot be found"), "{e}");
            assert!(!root.exists());
        }
        fs::create_dir_all(&addons).unwrap();
        check_addons_folder(&addons.join("OutsidePrices.lua")).unwrap();
        fs::remove_dir_all(&root).unwrap();
    }

    #[test]
    fn a_leftover_addons_folder_without_sellthat_stops_the_sync() {
        let root = std::env::temp_dir().join(format!("sellthat-leftover-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        let addons = root.join("AddOns");
        let dest = addons.join("SellThat_Data/OutsidePrices.lua");
        // What an older Companion left behind: its own addon, and prices in a SellThat folder without a TOC.
        fs::create_dir_all(addons.join("SellThat_Data")).unwrap();
        fs::write(addons.join("SellThat_Data/SellThat_Data_Camelot.toc"), "").unwrap();
        fs::create_dir_all(addons.join("SellThat/Data")).unwrap();
        let e = check_addons_folder(&dest).unwrap_err().to_string();
        assert!(e.contains("SellThat is not installed in") && e.contains("No request was sent"), "{e}");
        for toc in ["SellThat_Vanilla.toc", "SellThat_Camelot.toc"] {
            fs::write(addons.join("SellThat").join(toc), "").unwrap();
            check_addons_folder(&dest).unwrap();
            fs::remove_file(addons.join("SellThat").join(toc)).unwrap();
        }
        assert!(!dest.exists());
        fs::remove_dir_all(&root).unwrap();
    }
}

//! Which data source plugins are installed, which one the player chose and when it may sync again.
use crate::aggregate::{normalize_and_aggregate, MAX_HISTORY_DAYS};
use crate::model::{MarketSelection, RawObservation, SourceId, SourceReport};
use crate::paths::{config_file_path, read_state, update_state};
use crate::plugin::{Fetched, Manifest, Plugin, Replies};
use crate::web::{trim_cache, Session};
use anyhow::{anyhow, bail, ensure, Context, Result};
use serde::{Deserialize, Serialize};
use std::cell::{Cell, RefCell};
use std::collections::{BTreeMap, BTreeSet, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::time::Instant;

#[derive(Debug, Clone, Serialize, Deserialize)]
struct Chosen {
    id: String,
    /// The web hosts that the player saw when choosing the plugin.
    hosts: BTreeSet<String>,
}

#[derive(Debug, Default, Serialize, Deserialize)]
struct State {
    #[serde(default)]
    chosen: Option<Chosen>,
    /// Kept for each web host, so that a copied or renamed plugin cannot sync more often.
    #[serde(default)]
    hosts: BTreeMap<String, HostUse>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
struct HostUse {
    /// Start of the last sync, in Unix seconds.
    last: u64,
    /// Seconds from `last` until the next sync may start.
    wait: u64,
    /// Failed syncs in a row that reached the host.
    failures: u32,
}

/// The `plugins` folder and `plugins.json` in the Companion's config folder. Kept apart from config.json,
/// because the window saves its own copy of that file and could undo a choice made on the command line.
pub struct Store {
    root: PathBuf,
}

impl Store {
    pub fn open() -> Result<Self> {
        let config = config_file_path().ok_or_else(|| anyhow!("this computer has no config folder"))?;
        Ok(Self::at(config.parent().unwrap_or(Path::new("."))))
    }

    pub fn root(&self) -> &Path {
        &self.root
    }

    pub fn at(root: &Path) -> Self {
        Self { root: root.to_path_buf() }
    }

    pub fn folder(&self) -> PathBuf {
        self.root.join("plugins")
    }

    fn state_path(&self) -> PathBuf {
        self.root.join("plugins.json")
    }

    fn state(&self) -> Result<State> {
        read_state(&self.state_path())
    }

    /// Changes the state while no other Companion process can.
    fn update(&self, change: impl FnOnce(&mut State) -> Result<()>) -> Result<()> {
        update_state(&self.state_path(), change)
    }

    /// Reads an installed plugin. Runs nothing.
    pub fn load(&self, id: &str) -> Result<Plugin> {
        ensure!(!id.is_empty() && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-'), "{id:?} is not a plugin ID");
        let plugin = Plugin::load(&self.folder().join(id))?;
        ensure!(plugin.manifest.id == id, "the folder {id} holds the plugin {}. Rename the folder to the plugin ID", plugin.manifest.id);
        Ok(plugin)
    }

    /// Every folder in the plugins folder, in name order.
    pub fn list(&self) -> Result<Vec<(String, Result<Plugin>)>> {
        let entries = match fs::read_dir(self.folder()) {
            Ok(e) => e,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(Vec::new()),
            Err(e) => return Err(e).with_context(|| format!("read {}", self.folder().display())),
        };
        let mut names: Vec<String> = entries
            .flatten()
            .filter(|e| e.path().is_dir())
            .map(|e| e.file_name().to_string_lossy().into_owned())
            .filter(|n| !n.starts_with('.'))
            .collect();
        names.sort();
        Ok(names.into_iter().map(|n| { let p = self.load(&n); (n, p) }).collect())
    }

    pub fn chosen_id(&self) -> Result<Option<String>> {
        Ok(self.state()?.chosen.map(|c| c.id))
    }

    /// Call this only after the player saw the name, the credit and the hosts.
    pub fn choose(&self, seen: &Manifest) -> Result<()> {
        self.update(|state| {
            state.chosen = Some(Chosen { id: seen.id.clone(), hosts: seen.hosts.iter().cloned().collect() });
            Ok(())
        })
    }

    /// The chosen plugin, or None when the player chose none. Fails when its hosts changed.
    pub fn chosen(&self) -> Result<Option<Plugin>> {
        let Some(c) = self.state()?.chosen else { return Ok(None) };
        let plugin = self.load(&c.id)?;
        let hosts: BTreeSet<String> = plugin.manifest.hosts.iter().cloned().collect();
        if hosts != c.hosts {
            bail!("the plugin {} now uses other web hosts: {}. Run `sellthat-companion plugins use {}` to allow them", c.id, plugin.manifest.hosts.join(", "), c.id);
        }
        Ok(Some(plugin))
    }

    /// Minutes until a sync that waits at least `every` minutes after the last one. 0 means now.
    fn wait(state: &State, m: &Manifest, every: u64, now: u64) -> u64 {
        let left = |h: &HostUse| (h.last + h.wait.max(m.min_interval_minutes.max(every) * 60)).saturating_sub(now).div_ceil(60);
        // A time in the future means that the clock moved back.
        m.hosts.iter().filter_map(|h| state.hosts.get(h)).filter(|h| h.last <= now).map(left).max().unwrap_or(0)
    }

    /// Saves the start of a sync before the first request, so that a crash or a failure also counts.
    fn reserve(&self, m: &Manifest, now: u64) -> Result<()> {
        self.update(|state| {
            let wait = Self::wait(state, m, 0, now);
            ensure!(wait == 0, "{} can sync again in {wait} minutes. This protects the data source", m.name);
            for host in &m.hosts {
                let h = state.hosts.entry(host.clone()).or_default();
                (h.last, h.wait) = (now, m.min_interval_minutes * 60);
            }
            Ok(())
        })
    }

    /// Sets the wait after a sync. Each further failure in a row doubles it.
    fn finish(&self, m: &Manifest, end: &End, backoff_max_minutes: u64) -> Result<()> {
        let interval = m.min_interval_minutes * 60;
        self.update(|state| {
            for host in &m.hosts {
                let h = state.hosts.entry(host.clone()).or_default();
                h.failures = match end {
                    End { told_to_wait: true, .. } | End { failed: true, reached: true, .. } => h.failures.saturating_add(1),
                    End { failed: true, .. } => h.failures,
                    _ => 0,
                };
                let backoff = (interval << h.failures.saturating_sub(1).min(16)).min(backoff_max_minutes * 60);
                h.wait = interval.max(backoff).max(end.hold);
            }
            Ok(())
        })
    }

    /// What the window shows. Reads files only.
    pub fn view(&self) -> Result<View> {
        let installed = self.list()?.into_iter().map(|(id, p)| (id, p.map(|p| p.manifest).map_err(|e| format!("{e:#}")))).collect();
        Ok(View { installed, state: self.state()? })
    }

    /// The only way to go online.
    pub fn begin(self, now: u64) -> Result<LiveSync> {
        let plugin = self.chosen()?.ok_or_else(|| anyhow!("No data source is chosen. `sellthat-companion plugins list` shows the plugins folder and the installed plugins"))?;
        let lock = fs::File::create(self.root.join("sync.lock")).context("open sync.lock")?;
        if let Err(e) = lock.try_lock() {
            return Err(match e {
                fs::TryLockError::WouldBlock => Busy.into(),
                fs::TryLockError::Error(e) => anyhow::Error::new(e).context("lock sync.lock"),
            });
        }
        self.reserve(&plugin.manifest, now)?;
        let cache = self.root.join("cache");
        trim_cache(&cache, plugin.limits.cache_mb);
        let session = Rc::new(RefCell::new(Session::new(plugin.hosts(), plugin.limits, Some(cache))?));
        Ok(LiveSync { plugin, session, store: self, started: Instant::now(), failed: Cell::new(false), _lock: lock })
    }
}

/// Another Companion process or window is syncing.
#[derive(Debug)]
pub struct Busy;

impl std::fmt::Display for Busy {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("Another sync is running. Wait until it ends")
    }
}

impl std::error::Error for Busy {}

pub struct View {
    /// Folder name, and the manifest or why the plugin cannot be used.
    pub installed: Vec<(String, std::result::Result<Manifest, String>)>,
    state: State,
}

#[derive(Debug, PartialEq)]
pub enum Status {
    NoPlugin,
    Choose,
    Broken(String),
    /// The player did not allow this plugin yet.
    Review,
    /// The hosts that the player did not see.
    Changed(Vec<String>),
    /// No market in the profiles belongs to a game version that the plugin covers.
    OtherGame,
    /// Minutes.
    Wait(u64),
    Ready,
}

impl View {
    pub fn chosen_id(&self) -> Option<&str> {
        self.state.chosen.as_ref().map(|c| c.id.as_str())
    }

    pub fn manifest(&self, id: &str) -> Option<&Manifest> {
        self.installed.iter().find(|(i, _)| i == id)?.1.as_ref().ok()
    }

    /// Minutes until the background refresh is due for the allowed plugin.
    pub fn refresh_wait(&self, m: &Manifest, every: u64, now: u64) -> u64 {
        Store::wait(&self.state, m, every, now)
    }

    pub fn status(&self, picked: Option<&str>, has_market: bool, now: u64) -> Status {
        if self.installed.is_empty() {
            return Status::NoPlugin;
        }
        let m = match picked.and_then(|p| self.installed.iter().find(|(i, _)| i == p)) {
            None => return Status::Choose,
            Some((_, Err(e))) => return Status::Broken(e.clone()),
            Some((_, Ok(m))) => m,
        };
        let Some(chosen) = self.state.chosen.as_ref().filter(|c| c.id == m.id) else { return Status::Review };
        if m.hosts.iter().cloned().collect::<BTreeSet<_>>() != chosen.hosts {
            return Status::Changed(m.hosts.iter().filter(|h| !chosen.hosts.contains(*h)).cloned().collect());
        }
        if !has_market {
            return Status::OtherGame;
        }
        match Store::wait(&self.state, m, 0, now) {
            0 => Status::Ready,
            minutes => Status::Wait(minutes),
        }
    }
}

/// How a sync ended.
#[derive(Default)]
struct End {
    failed: bool,
    reached: bool,
    told_to_wait: bool,
    /// Seconds from the start of the sync that the source asked us to wait.
    hold: u64,
}

/// One sync for one or more markets. When it ends, also by an error, the wait for the next one is saved.
pub struct LiveSync {
    plugin: Plugin,
    session: Rc<RefCell<Session>>,
    store: Store,
    started: Instant,
    failed: Cell<bool>,
    /// Held until the sync ends. The system frees it after a crash.
    _lock: fs::File,
}

impl Drop for LiveSync {
    fn drop(&mut self) {
        let s = self.session.borrow();
        let hold = s.not_before.map_or(0, |t| t.duration_since(self.started).as_secs() + 1);
        let end = End { failed: self.failed.get(), reached: s.reached, told_to_wait: s.told_to_wait, hold };
        if let Err(e) = self.store.finish(&self.plugin.manifest, &end, self.plugin.limits.backoff_max_minutes) {
            eprintln!("Could not save the wait for the next sync: {e:#}");
        }
    }
}

pub fn begin_sync(now: u64) -> Result<LiveSync> {
    Store::open()?.begin(now)
}

/// Runs the plugin for one market. A failure becomes a report without rows, so the existing prices stay.
pub fn fetch<F: FnMut(String)>(sync: &LiveSync, market: &MarketSelection, now: u64, mut log: F) -> (Vec<SourceReport>, Vec<RawObservation>) {
    let m = &sync.plugin.manifest;
    log(format!("Fetching from {}...", m.name));
    let (label, rows, status) = match sync.plugin.fetch(market, now, &Replies::Live(sync.session.clone())) {
        Ok(got) => {
            let status = summary(&got);
            log(format!("{}: {status}", m.name));
            (got.label, got.rows, status)
        }
        Err(e) => {
            sync.failed.set(true);
            log(format!("{}: {e}", m.name));
            (market.display_label(), Vec::new(), format!("Error: {e}"))
        }
    };
    let id = SourceId::Plugin;
    let report = SourceReport {
        id,
        code: id.code().into(),
        name: m.name.clone(),
        credit: m.credit.clone(),
        url: m.home.clone(),
        fetched_at: now,
        market_label: label,
        item_count: items(&rows),
        observation_count: rows.len(),
        status,
    };
    (vec![report], rows)
}

fn items(rows: &[RawObservation]) -> usize {
    rows.iter().map(|r| r.item_id).collect::<HashSet<_>>().len()
}

fn summary(got: &Fetched) -> String {
    let mut notes = String::new();
    if got.bad_rows > 0 {
        notes += &format!("; {} bad rows skipped", got.bad_rows);
    }
    if let Some(w) = &got.warning {
        notes += &format!("; note: {w}");
    }
    format!("OK ({} items, {} points{notes})", items(&got.rows), got.rows.len())
}

/// What `plugins check` reports. With a recording it also runs the plugin. It never writes prices.
pub fn check(dir: &Path, market: &MarketSelection, replay: Option<&Path>) -> Result<(Manifest, Option<serde_json::Value>)> {
    let plugin = Plugin::load(dir)?;
    plugin.check()?;
    let Some(replay) = replay else { return Ok((plugin.manifest, None)) };
    let stamp = replay.join("now.txt");
    let now: u64 = fs::read_to_string(&stamp)
        .with_context(|| format!("read {}", stamp.display()))?
        .trim()
        .parse()
        .with_context(|| format!("{} must hold Unix seconds", stamp.display()))?;
    let got = plugin.fetch(market, now, &Replies::Recorded(replay.to_path_buf()))?;
    let kept = normalize_and_aggregate(now, market.clone(), Vec::new(), &got.rows, MAX_HISTORY_DAYS);
    let report = serde_json::json!({
        "market": market.market_key(), "rows": got.rows.len(), "bad_rows": got.bad_rows, "items": kept.items.len(),
        "label": got.label, "warning": got.warning, "requests": got.requests, "script_ms": got.script_ms as u64, "memory_mb": got.memory_mb,
    });
    Ok((plugin.manifest, Some(report)))
}

#[cfg(test)]
mod tests {
    use super::*;

    const NOW: u64 = 1_798_139_743;

    fn store(name: &str) -> Store {
        let root = std::env::temp_dir().join(format!("sellthat-plugins-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        let s = Store::at(&root);
        install(&s, "example", "example", "example.invalid");
        s
    }

    fn install(s: &Store, folder: &str, id: &str, host: &str) {
        let example = Path::new(env!("CARGO_MANIFEST_DIR")).join("plugins/example");
        let dir = s.folder().join(folder);
        fs::create_dir_all(&dir).unwrap();
        let mut m: serde_json::Value = serde_json::from_slice(&fs::read(example.join("plugin.json")).unwrap()).unwrap();
        m["id"] = id.into();
        m["hosts"] = serde_json::json!([host]);
        fs::write(dir.join("plugin.json"), m.to_string()).unwrap();
        fs::copy(example.join("source.lua"), dir.join("source.lua")).unwrap();
    }

    #[test]
    fn a_new_plugin_is_listed_but_not_chosen() {
        let s = store("new");
        install(&s, "wrong-folder", "other", "example.invalid");
        let list = s.list().unwrap();
        assert_eq!(list.iter().map(|(n, p)| (n.as_str(), p.is_ok())).collect::<Vec<_>>(), [("example", true), ("wrong-folder", false)]);
        assert!(s.chosen().unwrap().is_none());
        assert!(s.load("../example").is_err());
        assert!(Store::at(Path::new("no-such-folder")).list().unwrap().is_empty());
        fs::remove_dir_all(&s.root).unwrap();
    }

    #[test]
    fn changed_hosts_need_a_new_choice() {
        let s = store("hosts");
        s.choose(&s.load("example").unwrap().manifest).unwrap();
        assert_eq!(s.chosen().unwrap().unwrap().manifest.id, "example");
        install(&s, "example", "example", "other.invalid");
        let e = s.chosen().err().unwrap().to_string();
        assert!(e.contains("other.invalid") && e.contains("plugins use example"), "{e}");
        s.choose(&s.load("example").unwrap().manifest).unwrap();
        assert!(s.chosen().unwrap().is_some());
        fs::remove_dir_all(&s.root).unwrap();
    }

    #[test]
    fn the_interval_counts_from_the_start_of_every_sync() {
        let s = store("interval");
        let m = s.load("example").unwrap().manifest;
        s.reserve(&m, NOW).unwrap();
        let e = s.reserve(&m, NOW + 59 * 60 + 1).unwrap_err().to_string();
        assert!(e.contains("again in 1 minutes"), "{e}");
        // Choosing the plugin again does not reset the time.
        s.choose(&m).unwrap();
        assert!(s.reserve(&m, NOW + 60).is_err());
        s.reserve(&m, NOW + 60 * 60).unwrap();
        // Another ID for the same host does not help.
        let copy = Manifest { id: "copy".into(), ..m.clone() };
        assert!(s.reserve(&copy, NOW + 60 * 60 + 60).is_err());
        // The clock moved back by a day.
        s.reserve(&m, NOW - 86_400).unwrap();
        assert!(s.reserve(&m, NOW - 86_400 + 60).is_err());
        fs::remove_dir_all(&s.root).unwrap();
    }

    #[test]
    fn the_window_shows_each_state() {
        let s = store("view");
        let status = |picked: Option<&str>, market: bool| s.view().unwrap().status(picked, market, NOW);
        assert_eq!(Store::at(Path::new("no-such-folder")).view().unwrap().status(None, true, NOW), Status::NoPlugin);
        assert_eq!(status(None, true), Status::Choose);
        assert_eq!(status(Some("gone"), true), Status::Choose);
        assert_eq!(status(Some("example"), true), Status::Review);
        let m = s.load("example").unwrap().manifest;
        s.choose(&m).unwrap();
        assert_eq!(status(Some("example"), true), Status::Ready);
        assert_eq!(status(Some("example"), false), Status::OtherGame);
        s.reserve(&m, NOW).unwrap();
        assert_eq!(status(Some("example"), true), Status::Wait(60));
        install(&s, "example", "example", "other.invalid");
        assert_eq!(status(Some("example"), true), Status::Changed(vec!["other.invalid".into()]));
        fs::write(s.folder().join("example/plugin.json"), "{}").unwrap();
        assert!(matches!(status(Some("example"), true), Status::Broken(e) if e.contains("hosts")));
        fs::remove_dir_all(&s.root).unwrap();
    }

    #[test]
    fn a_sync_without_a_plugin_explains_what_to_do() {
        let s = store("none");
        let root = s.root.clone();
        let e = s.begin(NOW).err().unwrap().to_string();
        assert!(e.contains("No data source is chosen") && e.contains("plugins list"), "{e}");
        fs::remove_dir_all(&root).unwrap();
    }

    #[test]
    fn a_damaged_state_file_stops_the_sync() {
        let s = store("damaged");
        fs::write(s.state_path(), "{").unwrap();
        assert!(s.chosen().err().unwrap().to_string().contains("damaged"));
        fs::remove_dir_all(&s.root).unwrap();
    }

    #[test]
    fn failures_and_a_busy_source_lengthen_the_wait() {
        let s = store("backoff");
        let m = s.load("example").unwrap().manifest;
        let minutes = |end: End| {
            s.finish(&m, &end, 1440).unwrap();
            let state = s.state().unwrap();
            Store::wait(&state, &m, 0, state.hosts["example.invalid"].last)
        };
        let failed = || End { failed: true, reached: true, ..End::default() };
        s.reserve(&m, NOW).unwrap();
        assert_eq!([minutes(failed()), minutes(failed()), minutes(failed())], [60, 120, 240]);
        // No connection: the source did no work, so the wait does not grow.
        assert_eq!(minutes(End { failed: true, ..End::default() }), 240);
        for _ in 0..40 { minutes(failed()); }
        assert_eq!(minutes(failed()), 1440);
        assert_eq!(minutes(End { reached: true, ..End::default() }), 60);
        // The source asked for three hours. That counts even when the plugin caught the error.
        assert_eq!(minutes(End { reached: true, told_to_wait: true, hold: 3 * 3600, ..End::default() }), 180);
        fs::remove_dir_all(&s.root).unwrap();
    }

    #[test]
    fn only_one_sync_runs_at_a_time() {
        let s = store("busy");
        s.choose(&s.load("example").unwrap().manifest).unwrap();
        let root = s.root.clone();
        let first = s.begin(NOW).unwrap();
        // Long after the interval, but the first sync still runs.
        let later = NOW + 86_400;
        assert!(Store::at(&root).begin(later).err().unwrap().is::<Busy>());
        drop(first);
        // The refused sync did not count.
        drop(Store::at(&root).begin(later).unwrap());
        fs::remove_dir_all(&root).unwrap();
    }

    #[test]
    fn a_failed_plugin_reports_no_rows() {
        let s = store("failed");
        s.choose(&s.load("example").unwrap().manifest).unwrap();
        let root = s.root.clone();
        let sync = s.begin(NOW).unwrap();
        // example.invalid never resolves.
        let (reports, rows) = fetch(&sync, &MarketSelection::default(), NOW, |_| {});
        assert!(rows.is_empty() && reports[0].status.starts_with("Error: http_error"), "{}", reports[0].status);
        assert_eq!(reports[0].credit, "Data by Example");
        drop(sync);
        assert!(Store::at(&root).begin(NOW + 60).is_err());
        fs::remove_dir_all(&root).unwrap();
    }
}

//! The background refresh. The computer's scheduler starts `refresh run` every few minutes. This file decides
//! if a refresh is due, so that no web request and no access to the game drive happens before that.
use crate::paths::{load_config, read_state, update_state};
use crate::plugins::{Busy, Store};
use crate::schedule;
use anyhow::{bail, ensure, Result};
use clap::Subcommand;
use serde::{Deserialize, Serialize};
use serde_json::json;
use std::path::{Path, PathBuf};

pub const SHORTEST_MINUTES: u64 = 15;
const LONGEST_MINUTES: u64 = 10_080;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Good {
    pub at: u64,
    pub items: usize,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Problem {
    pub at: u64,
    pub text: String,
}

/// `refresh.json`. Kept apart from config.json, because the window saves its own copy of that file.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct State {
    pub on: bool,
    pub every_minutes: Option<u64>,
    /// The program that the job starts.
    pub program: Option<PathBuf>,
    pub last_check: Option<u64>,
    /// Start of the refresh that runs now.
    pub running: Option<u64>,
    pub last_good: Option<Good>,
    pub problem: Option<Problem>,
}

impl State {
    pub fn every(&self) -> u64 {
        self.every_minutes.unwrap_or_else(|| load_config().auto_sync_interval_mins).clamp(SHORTEST_MINUTES, LONGEST_MINUTES)
    }

    /// A crash can leave `running` behind.
    pub fn is_running(&self, now: u64) -> bool {
        self.running.is_some_and(|t| t <= now && now - t < 3600)
    }
}

#[derive(Debug, PartialEq)]
pub enum Outcome {
    Off,
    /// The player must choose or allow a plugin first.
    NoSource,
    NotDue,
    NoFolder,
    Busy,
    Failed,
    Done,
}

pub struct Refresh {
    path: PathBuf,
}

impl Refresh {
    pub fn at(root: &Path) -> Self {
        Self { path: root.join("refresh.json") }
    }

    pub fn open() -> Result<Self> {
        Ok(Self::at(Store::open()?.root()))
    }

    pub fn state(&self) -> Result<State> {
        read_state(&self.path)
    }

    pub fn update(&self, change: impl FnOnce(&mut State)) -> Result<()> {
        update_state(&self.path, |s| {
            change(s);
            Ok(())
        })
    }

    pub fn note_good(&self, now: u64, items: usize) -> Result<()> {
        self.update(|s| {
            s.last_good = Some(Good { at: now, items });
            s.problem = None;
        })
    }

    /// One check. `folder` looks for the game folder and `sync` returns the number of items.
    pub fn check(&self, store: &Store, now: u64, folder: impl FnOnce() -> Result<()>, sync: impl FnOnce() -> Result<usize>) -> Result<Outcome> {
        let state = self.state()?;
        if !state.on {
            return Ok(Outcome::Off);
        }
        self.update(|s| s.last_check = Some(now))?;
        // The window shows this state itself.
        let Ok(Some(plugin)) = store.chosen() else { return Ok(Outcome::NoSource) };
        if store.view()?.refresh_wait(&plugin.manifest, state.every(), now) > 0 {
            return Ok(Outcome::NotDue);
        }
        let problem = |text: String| self.update(|s| s.problem = Some(Problem { at: now, text }));
        if let Err(e) = folder() {
            problem(format!("{e:#}"))?;
            return Ok(Outcome::NoFolder);
        }
        self.update(|s| s.running = Some(now))?;
        let result = sync();
        self.update(|s| s.running = None)?;
        match result {
            Ok(items) => self.note_good(now, items).map(|()| Outcome::Done),
            Err(e) if e.is::<Busy>() => Ok(Outcome::Busy),
            Err(e) => problem(format!("{e:#}")).map(|()| Outcome::Failed),
        }
    }

    /// Registers the job. The switch turns on only when the computer accepts it.
    pub fn turn_on(&self, store: &Store, program: &Path, register: impl FnOnce(&Path) -> Result<()>) -> Result<()> {
        if store.chosen()?.is_none() {
            bail!("Choose and allow a data source plugin first");
        }
        ensure!(!is_temporary(program), "Move SellThat Companion to the Applications folder and open it again. Then turn this on");
        register(program)?;
        self.update(|s| {
            s.on = true;
            s.program = Some(program.to_path_buf());
            s.problem = None;
        })
    }

    /// The switch goes off first, so that a job that stays behind does nothing.
    pub fn turn_off(&self, unregister: impl FnOnce() -> Result<()>) -> Result<()> {
        self.update(|s| s.on = false)?;
        unregister()
    }

    /// Repairs the job after the app was moved or the job was deleted.
    pub fn repair(&self, store: &Store, program: &Path, registered: impl FnOnce() -> bool, register: impl FnOnce(&Path) -> Result<()>) -> Result<()> {
        let s = self.state()?;
        if !s.on || is_temporary(program) || (s.program.as_deref() == Some(program) && registered()) {
            return Ok(());
        }
        self.turn_on(store, program, register)
    }
}

/// macOS runs a downloaded app from a temporary folder until the player moves it.
fn is_temporary(program: &Path) -> bool {
    program.components().any(|c| c.as_os_str() == "AppTranslocation")
}

#[derive(Subcommand)]
pub enum RefreshAction {
    /// Refresh prices in the background. Registers a job for your user with the computer's scheduler.
    On {
        /// Minutes between refreshes, 15 to 10080. The data source plugin can ask for more.
        #[arg(long, value_parser = clap::value_parser!(u64).range(SHORTEST_MINUTES..=LONGEST_MINUTES))]
        every: Option<u64>,
    },
    /// Stop the background refresh and remove the job.
    Off,
    /// Show the last refresh, the next one and the last problem.
    Status,
    /// Refresh now if it is due. The scheduler runs this.
    #[command(hide = true)]
    Run,
}

pub fn run(action: &RefreshAction, as_json: bool, now: u64, folder: impl FnOnce() -> Result<()>, sync: impl FnOnce() -> Result<usize>) -> Result<()> {
    let result = act(action, as_json, now, folder, sync);
    if let (true, Err(e)) = (as_json, &result) {
        println!("{}", json!({"ok": false, "code": "companion_error", "message": format!("{e:#}")}));
        std::process::exit(1);
    }
    result
}

fn act(action: &RefreshAction, as_json: bool, now: u64, folder: impl FnOnce() -> Result<()>, sync: impl FnOnce() -> Result<usize>) -> Result<()> {
    let (store, refresh) = (Store::open()?, Refresh::open()?);
    match action {
        RefreshAction::On { every } => {
            refresh.turn_on(&store, &std::env::current_exe()?, schedule::register)?;
            if every.is_some() {
                refresh.update(|s| s.every_minutes = *every)?;
            }
        }
        RefreshAction::Off => refresh.turn_off(schedule::unregister)?,
        RefreshAction::Status => {}
        RefreshAction::Run => {
            let outcome = refresh.check(&store, now, folder, sync)?;
            println!("Background refresh: {outcome:?}");
            return Ok(());
        }
    }
    let s = refresh.state()?;
    let source = store.chosen();
    // The plugin can ask for more than the player chose.
    let every = s.every().max(source.as_ref().ok().and_then(Option::as_ref).map_or(0, |p| p.manifest.min_interval_minutes));
    let next = match (&source, s.on) {
        (Ok(Some(p)), true) => Some(store.view()?.refresh_wait(&p.manifest, every, now)),
        _ => None,
    };
    let problem = match &source {
        Err(e) if s.on => Some(format!("{e:#}")),
        _ => s.problem.as_ref().map(|p| p.text.clone()),
    };
    if as_json {
        println!("{}", json!({"ok": true, "on": s.on, "every_minutes": every, "next_in_minutes": next, "last_good": s.last_good, "last_check": s.last_check, "running": s.is_running(now), "problem": problem}));
        return Ok(());
    }
    println!("Background refresh: {}", if s.on { format!("on, every {every} minutes") } else { "off".into() });
    if let Some(g) = &s.last_good {
        println!("Last refresh: {} minutes ago, {} items", now.saturating_sub(g.at) / 60, g.items);
    }
    if let Some(m) = next {
        println!("Next refresh: {}", if m == 0 { "at the next check, within 10 minutes".into() } else { format!("in {m} minutes") });
    }
    if let Some(p) = problem {
        println!("Problem: {p}");
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use anyhow::anyhow;
    use std::cell::Cell;
    use std::fs;

    const NOW: u64 = 1_798_139_743;

    fn setup(name: &str) -> (PathBuf, Store, Refresh) {
        let root = std::env::temp_dir().join(format!("sellthat-refresh-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        let example = Path::new(env!("CARGO_MANIFEST_DIR")).join("plugins/example");
        let dir = root.join("plugins/example");
        fs::create_dir_all(&dir).unwrap();
        for f in ["plugin.json", "source.lua"] {
            fs::copy(example.join(f), dir.join(f)).unwrap();
        }
        let store = Store::at(&root);
        store.choose(&store.load("example").unwrap().manifest).unwrap();
        let refresh = Refresh::at(&root);
        refresh.turn_on(&store, Path::new("/apps/companion"), |_| Ok(())).unwrap();
        refresh.update(|s| s.every_minutes = Some(120)).unwrap();
        (root, store, refresh)
    }

    /// Runs one check. The sync reserves its time like a real one. Returns the outcome and if folder and sync ran.
    fn check(root: &Path, now: u64) -> (Outcome, bool, bool) {
        let (looked, synced) = (Cell::new(false), Cell::new(false));
        let out = Refresh::at(root).check(&Store::at(root), now, || { looked.set(true); Ok(()) }, || {
            synced.set(true);
            Store::at(root).begin(now).map(|_| 7)
        }).unwrap();
        (out, looked.get(), synced.get())
    }

    #[test]
    fn a_check_syncs_only_when_a_refresh_is_due() {
        let (root, _, refresh) = setup("due");
        assert_eq!(check(&root, NOW), (Outcome::Done, true, true));
        assert_eq!(refresh.state().unwrap().last_good, Some(Good { at: NOW, items: 7 }));
        // The plugin allows 60 minutes, but the player chose 120. The game drive is left alone.
        assert_eq!(check(&root, NOW + 119 * 60), (Outcome::NotDue, false, false));
        // After a long sleep, one refresh runs.
        assert_eq!(check(&root, NOW + 86_400), (Outcome::Done, true, true));
        assert_eq!(check(&root, NOW + 86_400 + 600), (Outcome::NotDue, false, false));
        // A sync by the player counts.
        drop(Store::at(&root).begin(NOW + 86_400 + 100 * 60).unwrap());
        assert_eq!(check(&root, NOW + 86_400 + 130 * 60).0, Outcome::NotDue);
        // The clock moved back.
        assert_eq!(check(&root, NOW).0, Outcome::Done);
        // The plugin's interval wins over a shorter choice.
        refresh.update(|s| s.every_minutes = Some(15)).unwrap();
        assert_eq!(check(&root, NOW + 30 * 60).0, Outcome::NotDue);
        fs::remove_dir_all(&root).unwrap();
    }

    #[test]
    fn a_problem_stays_visible_until_a_good_refresh() {
        let (root, store, refresh) = setup("problem");
        let text = || refresh.state().unwrap().problem.map(|p| p.text);
        let out = refresh.check(&store, NOW, || Err(anyhow!("no folder")), || panic!("synced without a folder")).unwrap();
        assert_eq!((out, text()), (Outcome::NoFolder, Some("no folder".into())));
        let out = refresh.check(&store, NOW, || Ok(()), || Err(anyhow!("no answer"))).unwrap();
        assert_eq!((out, text()), (Outcome::Failed, Some("no answer".into())));
        assert_eq!(refresh.state().unwrap().running, None);
        // Another sync is not a problem.
        let out = refresh.check(&store, NOW, || Ok(()), || Err(Busy.into())).unwrap();
        assert_eq!((out, text()), (Outcome::Busy, Some("no answer".into())));
        // The missing folder and the failures above did not use up the interval.
        assert_eq!(check(&root, NOW).0, Outcome::Done);
        assert_eq!(text(), None);
        fs::remove_dir_all(&root).unwrap();
    }

    #[test]
    fn nothing_runs_when_off_or_when_the_plugin_changed_its_hosts() {
        let (root, _, refresh) = setup("off");
        let file = root.join("plugins/example/plugin.json");
        let old = fs::read_to_string(&file).unwrap();
        fs::write(&file, old.replace("\"example.invalid\"", "\"other.invalid\"")).unwrap();
        assert_eq!(check(&root, NOW), (Outcome::NoSource, false, false));
        fs::write(&file, old).unwrap();
        refresh.turn_off(|| Ok(())).unwrap();
        assert_eq!(check(&root, NOW), (Outcome::Off, false, false));
        fs::write(&refresh.path, "{").unwrap();
        assert!(refresh.state().unwrap_err().to_string().contains("damaged"));
        fs::remove_dir_all(&root).unwrap();
    }

    #[test]
    fn the_switch_follows_the_job() {
        let (root, store, refresh) = setup("switch");
        let on = || refresh.state().unwrap().on;
        refresh.turn_off(|| Err(anyhow!("busy"))).unwrap_err();
        assert!(!on(), "off must hold even when the job stays");
        assert!(refresh.turn_on(&store, Path::new("/a"), |_| Err(anyhow!("access is denied"))).is_err() && !on());
        let temporary = Path::new("/private/var/folders/x/AppTranslocation/1/d/App.app/Contents/MacOS/c");
        assert!(refresh.turn_on(&store, temporary, |_| panic!("registered")).unwrap_err().to_string().contains("Applications") && !on());
        // Off: nothing to repair.
        refresh.repair(&store, Path::new("/b"), || false, |_| panic!("registered")).unwrap();
        refresh.turn_on(&store, Path::new("/a"), |_| Ok(())).unwrap();
        refresh.repair(&store, Path::new("/a"), || true, |_| panic!("registered")).unwrap();
        let again = Cell::new(0);
        let register = |_: &Path| { again.set(again.get() + 1); Ok(()) };
        refresh.repair(&store, Path::new("/a"), || false, register).unwrap();
        refresh.repair(&store, Path::new("/b"), || true, register).unwrap();
        assert_eq!((again.get(), refresh.state().unwrap().program), (2, Some("/b".into())));
        // Without a chosen plugin the switch stays off.
        let empty = root.join("empty");
        assert!(Refresh::at(&empty).turn_on(&Store::at(&empty), Path::new("/a"), |_| panic!("registered")).is_err());
        fs::remove_dir_all(&root).unwrap();
    }
}

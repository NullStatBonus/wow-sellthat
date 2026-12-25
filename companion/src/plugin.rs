//! Loads a data source plugin and runs it in a Luau sandbox. The contract is plugins/spec/v1.
use crate::model::{conservative_copper, unix_to_utc_day, MarketSelection, RawObservation, SourceId, MAX_LUA_COPPER};
use crate::web::{Hosts, Session};
use mlua::{chunk::ChunkMode, Function, Lua, LuaOptions, StdLib, Table, Value, VmState};
use reqwest::Url;
use serde::Deserialize;
use std::cell::{Cell, RefCell};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::sync::LazyLock;
use std::time::{Duration, Instant};

/// The published spec is the only place for the manifest rules, the limits and the error codes.
const API: &str = include_str!("../plugins/spec/v1/api.json");
const MANIFEST_SCHEMA: &str = include_str!("../plugins/spec/v1/manifest.schema.json");

#[derive(Debug, Clone, Copy, Deserialize)]
pub struct Limits {
    pub memory_mb: usize,
    /// Script time. Time spent waiting for a reply does not count.
    pub script_seconds: f64,
    /// Requests for one market.
    requests: u32,
    /// Requests for one sync, with redirects.
    pub(crate) sync_requests: u32,
    pub(crate) request_spacing_ms: u64,
    /// The longest wait after failed syncs.
    pub(crate) backoff_max_minutes: u64,
    /// The longest wait that a source can ask for.
    pub(crate) hold_max_minutes: u64,
    pub(crate) cache_mb: u64,
    pub(crate) redirects: usize,
    pub(crate) reply_mb: u64,
    pub(crate) connect_seconds: u64,
    pub(crate) reply_seconds: u64,
    pub(crate) rows: usize,
    script_kb: u64,
}

#[derive(Deserialize)]
struct Api {
    limits: Limits,
    errors: BTreeMap<String, String>,
}

static SPEC: LazyLock<Api> = LazyLock::new(|| serde_json::from_str(API).expect("api.json"));
static SCHEMA: LazyLock<jsonschema::Validator> =
    LazyLock::new(|| jsonschema::validator_for(&serde_json::from_str(MANIFEST_SCHEMA).expect("schema JSON")).expect("schema"));

/// A failure with a code from api.json.
#[derive(Debug, Clone, PartialEq)]
pub struct Failure {
    pub code: String,
    pub message: String,
}

pub type Result<T> = std::result::Result<T, Failure>;

impl std::fmt::Display for Failure {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}: {}", self.code, self.message)
    }
}

impl std::error::Error for Failure {}

pub(crate) fn fail(code: &str, message: impl std::fmt::Display) -> Failure {
    debug_assert!(SPEC.errors.contains_key(code), "{code} is not in api.json");
    Failure { code: code.into(), message: message.to_string() }
}

fn throw(code: &str, message: impl std::fmt::Display) -> mlua::Error {
    mlua::Error::external(fail(code, message))
}

/// Finds the code of a script error. Only the first line of other errors is kept.
fn failure(e: mlua::Error) -> Failure {
    if let Some(f) = e.downcast_ref::<Failure>() {
        return f.clone();
    }
    let mut cause = &e;
    while let mlua::Error::CallbackError { cause: inner, .. } = cause {
        cause = inner;
    }
    let text = e.to_string();
    let line = text.lines().next().unwrap_or("");
    if matches!(cause, mlua::Error::MemoryError(_)) { fail("memory_limit", line) } else { fail("script_error", line) }
}

#[derive(Debug, Clone, Deserialize)]
pub struct Manifest {
    pub id: String,
    pub name: String,
    pub version: String,
    pub credit: String,
    pub home: String,
    pub flavors: Vec<String>,
    pub hosts: Vec<String>,
    pub min_interval_minutes: u64,
}

impl Manifest {
    pub fn parse(text: &str) -> Result<Self> {
        let v: serde_json::Value = serde_json::from_str(text).map_err(|e| fail("bad_manifest", e))?;
        let wrong: Vec<String> = SCHEMA.iter_errors(&v).map(|e| format!("{} {e}", e.instance_path())).collect();
        if !wrong.is_empty() {
            return Err(fail("bad_manifest", wrong.join("; ").trim()));
        }
        serde_json::from_value(v).map_err(|e| fail("bad_manifest", e))
    }
}

/// Where the replies come from.
#[derive(Clone)]
pub enum Replies {
    /// A request reads `<last part of the path>.json` from this folder. Nothing goes online.
    Recorded(PathBuf),
    Live(Rc<RefCell<Session>>),
}

pub struct Plugin {
    pub manifest: Manifest,
    script: String,
    pub limits: Limits,
    #[cfg(test)]
    pub local: Option<u16>,
}

#[derive(Debug)]
pub struct Fetched {
    pub rows: Vec<RawObservation>,
    /// Rows with a wrong type or a value out of range.
    pub bad_rows: usize,
    pub label: String,
    pub warning: Option<String>,
    pub requests: u32,
    pub script_ms: u128,
    pub memory_mb: usize,
}

fn whole(v: &Value, max: u64) -> std::result::Result<Option<u64>, ()> {
    let n = match v {
        Value::Nil => return Ok(None),
        Value::Integer(i) => *i as f64,
        Value::Number(n) => *n,
        _ => return Err(()),
    };
    if n >= 0.0 && n.fract() == 0.0 && n <= max as f64 { Ok(Some(n as u64)) } else { Err(()) }
}

type RawRow = (Value, Value, Value, Value, Value, Value, Value);

/// Ok(None): a valid row without a usable price.
fn observation(r: &RawRow) -> std::result::Result<Option<RawObservation>, ()> {
    let id = whole(&r.0, u32::MAX as u64)?.filter(|&x| x > 0).ok_or(())?;
    let time = whole(&r.1, MAX_LUA_COPPER)?.filter(|&x| x > 0).ok_or(())?;
    let (low, value, median) = (whole(&r.2, MAX_LUA_COPPER)?, whole(&r.3, MAX_LUA_COPPER)?, whole(&r.4, MAX_LUA_COPPER)?);
    let qty = whole(&r.5, MAX_LUA_COPPER)?.map(|x| x.min(u32::MAX as u64) as u32);
    let sold = match &r.6 {
        Value::Nil => None,
        Value::Integer(i) if *i >= 0 => Some(*i as f64),
        Value::Number(n) if n.is_finite() && *n >= 0.0 => Some(*n),
        _ => return Err(()),
    };
    Ok(conservative_copper(low, value, median).map(|copper| RawObservation {
        source: SourceId::Plugin,
        item_id: id as u32,
        utc_day: unix_to_utc_day(time),
        copper,
        qty,
        sold_per_day_milli: sold.map(|s| (s * 1000.0).floor().min(u32::MAX as f64) as u32),
    }))
}

impl Plugin {
    pub fn load(dir: &Path) -> Result<Self> {
        let read = |name: &str, code: &str| std::fs::read_to_string(dir.join(name)).map_err(|e| fail(code, format!("{}: {e}", dir.join(name).display())));
        Self::new(&read("plugin.json", "bad_manifest")?, read("source.lua", "bad_script")?)
    }

    pub fn new(manifest: &str, script: String) -> Result<Self> {
        let limits = SPEC.limits;
        if script.len() as u64 > limits.script_kb * 1024 { return Err(fail("bad_script", format!("source.lua is larger than {} KB", limits.script_kb))); }
        Ok(Self {
            manifest: Manifest::parse(manifest)?,
            script,
            limits,
            #[cfg(test)]
            local: None,
        })
    }

    /// Starts the sandbox and runs the script body. Returns the clock that stops it.
    fn start(&self) -> mlua::Result<(Lua, Table, Rc<Cell<Instant>>)> {
        // No coroutine, os, io, package or debug library.
        let lua = Lua::new_with(StdLib::TABLE | StdLib::STRING | StdLib::MATH, LuaOptions::default())?;
        for name in ["load", "loadstring", "loadfile", "dofile", "require", "collectgarbage", "getfenv", "setfenv", "newproxy", "print"] {
            lua.globals().raw_set(name, Value::Nil)?;
        }
        lua.set_memory_limit(self.limits.memory_mb * 1024 * 1024)?;
        lua.sandbox(true)?;
        let end = Rc::new(Cell::new(Instant::now() + Duration::from_secs_f64(self.limits.script_seconds)));
        let clock = end.clone();
        lua.set_interrupt(move |_| {
            if Instant::now() > clock.get() { Err(throw("time_limit", "the script ran too long")) } else { Ok(VmState::Continue) }
        });
        let source: Table = lua.load(self.script.as_str()).set_name("=source.lua").set_mode(ChunkMode::Text).eval()?;
        Ok((lua, source, end))
    }

    pub fn hosts(&self) -> Hosts {
        Hosts {
            listed: self.manifest.hosts.clone(),
            #[cfg(test)]
            local: self.local,
        }
    }

    pub fn check(&self) -> Result<()> {
        let bad = |e| { let f = failure(e); if f.code == "script_error" { fail("bad_script", f.message) } else { f } };
        let (_lua, source, _) = self.start().map_err(bad)?;
        source.get::<Function>("fetch").map(|_| ()).map_err(|_| fail("bad_script", "source.lua must return a table with a fetch function"))
    }

    pub fn fetch(&self, market: &MarketSelection, now: u64, replies: &Replies) -> Result<Fetched> {
        self.check()?;
        if !self.manifest.flavors.iter().any(|f| f == market.flavor.as_str()) {
            return Err(fail("no_rows", format!("{} has no {} data", self.manifest.name, market.flavor)));
        }
        let started = Instant::now();
        let limits = self.limits;
        let (hosts, replies) = (self.hosts(), replies.clone());
        let (rows, bad, requests, waited) = (Rc::new(RefCell::new(Vec::new())), Rc::new(Cell::new(0usize)), Rc::new(Cell::new(0u32)), Rc::new(Cell::new(Duration::ZERO)));
        let peak = Rc::new(Cell::new(0usize));
        let (lua, source, end) = self.start().map_err(failure)?;
        let run = || -> mlua::Result<(String, Option<String>)> {
            let host = lua.create_table()?;
            let (rq, wt, pk, clock) = (requests.clone(), waited.clone(), peak.clone(), end.clone());
            host.set("get_json", lua.create_function(move |lua, (url, query): (String, Option<BTreeMap<String, Value>>)| {
                let mut url = Url::parse(&url).map_err(|e| throw("bad_request", format!("{url}: {e}")))?;
                if !hosts.allow(&url) {
                    return Err(throw("blocked_host", format!("{} is not an https address on a host in plugin.json", url.host_str().unwrap_or("the address"))));
                }
                rq.set(rq.get() + 1);
                if rq.get() > limits.requests { return Err(throw("too_many_requests", format!("the limit is {}", limits.requests))); }
                for (k, v) in query.unwrap_or_default() {
                    if matches!(v, Value::String(_) | Value::Integer(_) | Value::Number(_)) { url.query_pairs_mut().append_pair(&k, &v.to_string()?); }
                    else { return Err(throw("bad_request", format!("query {k} must be text or a number"))); }
                }
                let t = Instant::now();
                let body = match &replies {
                    Replies::Recorded(dir) => {
                        let name = url.path_segments().and_then(|mut s| s.next_back()).unwrap_or("").to_string();
                        if name.is_empty() || !name.bytes().all(|b| b.is_ascii_alphanumeric()) { return Err(throw("http_error", "no recording for this address")); }
                        std::fs::read(dir.join(format!("{name}.json"))).map_err(|e| throw("http_error", format!("recording {name}.json: {e}")))
                    }
                    Replies::Live(session) => session.borrow_mut().get(url).map_err(mlua::Error::external),
                };
                wt.set(wt.get() + t.elapsed());
                clock.set(clock.get() + t.elapsed());
                let body = body?;
                // Check the text first, so that a later error can only be the memory limit.
                serde_json::from_slice::<serde::de::IgnoredAny>(&body).map_err(|e| throw("bad_json", e))?;
                let mut de = serde_json::Deserializer::from_slice(&body);
                let v: Value = serde_transcode::transcode(&mut de, mlua::serde::Serializer::new(lua))
                    .map_err(|e| throw("memory_limit", format!("the reply does not fit: {e}")))?;
                pk.set(pk.get().max(lua.used_memory()));
                Ok(v)
            })?)?;
            let (rw, bd) = (rows.clone(), bad.clone());
            host.set("emit", lua.create_function(move |_, r: RawRow| {
                match observation(&r) {
                    Ok(Some(o)) => {
                        let mut rw = rw.borrow_mut();
                        if rw.len() >= limits.rows { return Err(throw("too_many_rows", format!("the limit is {}", limits.rows))); }
                        rw.push(o);
                    }
                    Ok(None) => {}
                    Err(()) => bd.set(bd.get() + 1),
                }
                Ok(())
            })?)?;
            host.set("null", Value::NULL)?;
            host.set("now", now)?;
            host.set_readonly(true);
            let m = lua.create_table()?;
            m.set("flavor", market.flavor.as_str())?;
            m.set("region", market.region.as_str())?;
            m.set("ruleset", format!("{:?}", market.ruleset).to_lowercase())?;
            m.set("faction", market.faction.as_str())?;
            let ret: Option<Table> = source.get::<Function>("fetch")?.call((m, host))?;
            match ret {
                Some(t) => Ok((t.get::<Option<String>>("label")?.unwrap_or_default(), t.get("warning")?)),
                None => Ok((String::new(), None)),
            }
        };
        let (label, warning) = run().map_err(failure)?;
        let rows = std::mem::take(&mut *rows.borrow_mut());
        if rows.is_empty() { return Err(fail("no_rows", format!("the plugin sent no usable row and {} bad rows", bad.get()))); }
        Ok(Fetched {
            rows,
            bad_rows: bad.get(),
            label: label.chars().filter(|c| !c.is_control()).take(120).collect(),
            warning: warning.map(|w| w.chars().filter(|c| !c.is_control()).take(200).collect()),
            requests: requests.get(),
            script_ms: started.elapsed().saturating_sub(waited.get()).as_millis(),
            memory_mb: peak.get().max(lua.used_memory()) / 1048576,
        })
    }
}

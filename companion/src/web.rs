//! The only way for a plugin to go online. One session serves one whole sync and protects the data provider:
//! one connection at a time that stays open, a pause between requests, no retries, no repeated downloads,
//! and a stop when the provider asks for one. The numbers are in plugins/spec/v1/api.json.
use crate::paths::write_bytes_atomic;
use crate::plugin::{fail, Failure, Limits, Result};
use reqwest::blocking::{Client, Response};
use reqwest::header::{HeaderMap, HeaderName, CACHE_CONTROL, ETAG, IF_MODIFIED_SINCE, IF_NONE_MATCH, LAST_MODIFIED, LOCATION, RETRY_AFTER};
use reqwest::{redirect::Policy, StatusCode, Url};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs;
use std::hash::{DefaultHasher, Hash, Hasher};
use std::io::Read;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant, SystemTime};

const USER_AGENT: &str = concat!("SellThat-Companion/", env!("CARGO_PKG_VERSION"), " (+https://github.com/NullStatBonus/wow-sellthat)");
const MB: u64 = 1024 * 1024;

/// The hosts that a plugin may reach.
#[derive(Clone)]
pub struct Hosts {
    pub listed: Vec<String>,
    /// Tests may also reach a server on this port of 127.0.0.1.
    #[cfg(test)]
    pub local: Option<u16>,
}

impl Hosts {
    /// https, a listed host, the default port and no login. Also applied to every redirect.
    pub fn allow(&self, url: &Url) -> bool {
        #[cfg(test)]
        if self.local.is_some() && url.host_str() == Some("127.0.0.1") && url.port() == self.local {
            return true;
        }
        url.scheme() == "https"
            && url.port().is_none()
            && url.username().is_empty()
            && url.password().is_none()
            && url.domain().is_some_and(|d| self.listed.iter().any(|h| h == d))
    }
}

/// The first line of a saved reply. The reply follows it.
#[derive(Serialize, Deserialize)]
struct Saved {
    url: String,
    etag: Option<String>,
    modified: Option<String>,
}

pub struct Session {
    hosts: Hosts,
    limits: Limits,
    client: Client,
    cache: Option<PathBuf>,
    sent: u32,
    last: Option<Instant>,
    seen: HashMap<String, Vec<u8>>,
    seen_bytes: u64,
    refused: Option<Failure>,
    /// The provider answered, or may have worked on a request.
    pub reached: bool,
    /// The provider said that it gets too many requests or is overloaded.
    pub told_to_wait: bool,
    /// When this moment is known, no sync may start before it.
    pub not_before: Option<Instant>,
}

impl Session {
    pub fn new(hosts: Hosts, limits: Limits, cache: Option<PathBuf>) -> Result<Self> {
        let client = Client::builder()
            .user_agent(USER_AGENT)
            .gzip(true)
            .connect_timeout(Duration::from_secs(limits.connect_seconds))
            .timeout(Duration::from_secs(limits.reply_seconds))
            .pool_max_idle_per_host(1)
            // Redirects are followed in `get`, so that each one is checked, counted and paced.
            .redirect(Policy::none())
            .build()
            .map_err(|e| fail("http_error", e))?;
        Ok(Self {
            hosts, limits, client, cache, sent: 0, last: None, seen: HashMap::new(), seen_bytes: 0,
            refused: None, reached: false, told_to_wait: false, not_before: None,
        })
    }

    pub fn get(&mut self, mut url: Url) -> Result<Vec<u8>> {
        let key = url.to_string();
        if let Some(body) = self.seen.get(&key) {
            return Ok(body.clone());
        }
        let saved = self.read_saved(&key);
        for hop in 0..=self.limits.redirects {
            if !self.hosts.allow(&url) {
                return Err(fail("blocked_host", format!("redirect to {}", url.host_str().unwrap_or("?"))));
            }
            let shown = url.path().to_string();
            let known = saved.as_ref().filter(|_| hop == 0);
            let mut resp = self.send(&url, known.map(|(s, _)| s))?;
            let status = resp.status();
            if let (StatusCode::NOT_MODIFIED, Some((_, body))) = (status, known) {
                let body = body.clone();
                self.remember(key, &body);
                return Ok(body);
            }
            if !status.is_success() {
                // Read a short rest, so that the connection can be used again.
                let _ = std::io::copy(&mut resp.by_ref().take(64 * 1024), &mut std::io::sink());
                self.last = Some(Instant::now());
            }
            if let (true, Some(to)) = (status.is_redirection(), text(resp.headers(), LOCATION)) {
                url = url.join(&to).map_err(|e| fail("http_error", format!("redirect from {shown}: {e}")))?;
                continue;
            }
            if matches!(status, StatusCode::TOO_MANY_REQUESTS | StatusCode::SERVICE_UNAVAILABLE) {
                let e = fail("rate_limited", format!("GET {shown}: the source answered {status}"));
                self.told_to_wait = true;
                self.not_before = text(resp.headers(), RETRY_AFTER).and_then(|v| retry_after(&v)).map(|d| {
                    Instant::now() + d.min(Duration::from_secs(self.limits.hold_max_minutes * 60))
                });
                self.refused = Some(e.clone());
                return Err(e);
            }
            if !status.is_success() {
                return Err(fail("http_error", format!("GET {shown}: the source answered {status}")));
            }
            let meta = Saved { url: key.clone(), etag: text(resp.headers(), ETAG), modified: text(resp.headers(), LAST_MODIFIED) };
            let keep = hop == 0
                && (meta.etag.is_some() || meta.modified.is_some())
                && !text(resp.headers(), CACHE_CONTROL).is_some_and(|c| c.to_ascii_lowercase().contains("no-store"));
            let max = self.limits.reply_mb * MB;
            let mut body = Vec::new();
            let read = resp.take(max + 1).read_to_end(&mut body);
            self.last = Some(Instant::now());
            read.map_err(|e| fail("http_error", format!("read {shown}: {e}")))?;
            if body.len() as u64 > max {
                return Err(fail("too_large", format!("{shown} is larger than {} MB", self.limits.reply_mb)));
            }
            if keep {
                self.save(&meta, &body);
            }
            self.remember(key, &body);
            return Ok(body);
        }
        Err(fail("http_error", "too many redirects"))
    }

    /// One request, after the pause. Never tries again.
    fn send(&mut self, url: &Url, known: Option<&Saved>) -> Result<Response> {
        if let Some(e) = &self.refused {
            return Err(e.clone());
        }
        if self.sent >= self.limits.sync_requests {
            return Err(fail("too_many_requests", format!("the limit for one sync is {}", self.limits.sync_requests)));
        }
        if let Some(last) = self.last {
            std::thread::sleep(Duration::from_millis(self.limits.request_spacing_ms).saturating_sub(last.elapsed()));
        }
        self.sent += 1;
        let mut req = self.client.get(url.clone());
        if let Some(s) = known {
            if let Some(v) = &s.etag {
                req = req.header(IF_NONE_MATCH, v);
            }
            if let Some(v) = &s.modified {
                req = req.header(IF_MODIFIED_SINCE, v);
            }
        }
        let got = req.send();
        self.last = Some(Instant::now());
        self.reached |= !got.as_ref().is_err_and(|e| e.is_connect());
        got.map_err(|e| fail("http_error", format!("GET {}: {}", url.path(), e.without_url())))
    }

    /// The same address is read once in a sync, also when several markets need it.
    fn remember(&mut self, key: String, body: &[u8]) {
        if self.seen_bytes + body.len() as u64 <= self.limits.reply_mb * MB {
            self.seen_bytes += body.len() as u64;
            self.seen.insert(key, body.to_vec());
        }
    }

    fn saved_path(&self, url: &str) -> Option<PathBuf> {
        let mut h = DefaultHasher::new();
        url.hash(&mut h);
        Some(self.cache.as_ref()?.join(format!("{:016x}", h.finish())))
    }

    fn read_saved(&self, url: &str) -> Option<(Saved, Vec<u8>)> {
        let mut bytes = fs::read(self.saved_path(url)?).ok()?;
        let end = bytes.iter().position(|&b| b == b'\n')?;
        let saved: Saved = serde_json::from_slice(&bytes[..end]).ok()?;
        (saved.url == url).then(|| (saved, bytes.split_off(end + 1)))
    }

    /// Saving can fail without harm: the next sync then downloads the reply again.
    fn save(&self, meta: &Saved, body: &[u8]) {
        let (Some(path), Ok(mut bytes)) = (self.saved_path(&meta.url), serde_json::to_vec(meta)) else { return };
        bytes.push(b'\n');
        bytes.extend_from_slice(body);
        let _ = write_bytes_atomic(&path, &bytes);
    }
}

/// Deletes the oldest saved replies until the rest fits.
pub fn trim_cache(dir: &Path, max_mb: u64) {
    let mut files: Vec<_> = fs::read_dir(dir)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| { let m = e.metadata().ok()?; Some((m.modified().ok()?, m.len(), e.path())) })
        .collect();
    files.sort();
    let mut total: u64 = files.iter().map(|f| f.1).sum();
    for (_, len, path) in files {
        if total <= max_mb * MB {
            break;
        }
        if fs::remove_file(path).is_ok() {
            total -= len;
        }
    }
}

fn text(headers: &HeaderMap, name: HeaderName) -> Option<String> {
    headers.get(name)?.to_str().ok().map(str::to_owned)
}

/// Seconds, or a date.
fn retry_after(v: &str) -> Option<Duration> {
    match v.trim().parse() {
        Ok(s) => Some(Duration::from_secs(s)),
        Err(_) => Some(httpdate::parse_http_date(v.trim()).ok()?.duration_since(SystemTime::now()).unwrap_or_default()),
    }
}

//! Runs every case in plugins/spec/v1/cases.json, the example and the web limits.
use crate::model::MarketSelection;
use crate::plugin::{Failure, Fetched, Manifest, Plugin, Replies};
use crate::web::{trim_cache, Session};
use serde_json::Value;
use std::cell::RefCell;
use std::path::PathBuf;
use std::rc::Rc;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

fn cases() -> Value {
    serde_json::from_str(include_str!("../plugins/spec/v1/cases.json")).unwrap()
}

fn run(body: &str) -> Result<Fetched, Failure> {
    let c = cases();
    let mut p = Plugin::new(&c["manifest"].to_string(), format!("return {{ fetch = function(market, host) {body} end }}"))?;
    p.limits.memory_mb = 64;
    p.limits.script_seconds = 0.5;
    p.fetch(&MarketSelection::default(), c["now"].as_u64().unwrap(), &Replies::Recorded("no-such-folder".into()))
}

#[test]
fn manifests() {
    let c = cases();
    for case in c["manifests"].as_array().unwrap() {
        let mut m = c["manifest"].clone();
        for (k, v) in case["set"].as_object().unwrap() {
            if v.is_null() { m.as_object_mut().unwrap().remove(k); } else { m[k] = v.clone(); }
        }
        let got = Manifest::parse(&m.to_string());
        assert_eq!(got.is_ok(), case["ok"], "{}: {got:?}", case["name"]);
        if let Err(e) = got { assert_eq!(e.code, "bad_manifest"); }
    }
}

#[test]
fn rows() {
    for case in cases()["rows"].as_array().unwrap() {
        let args: Vec<String> = case["args"].as_array().unwrap().iter().map(|v| if v.is_null() { "nil".into() } else { v.to_string() }).collect();
        // The first row is always good, so that the run succeeds.
        let got = run(&format!("host.emit(1, host.now, 1) host.emit({})", args.join(", "))).unwrap();
        let want = &case["expect"];
        assert_eq!(got.bad_rows, (want == "bad") as usize, "{case}");
        assert_eq!(got.rows.len(), 1 + want.is_object() as usize, "{case}");
        if want.is_object() {
            let r = &got.rows[1];
            let is = serde_json::json!({"item_id": r.item_id, "day": r.utc_day, "copper": r.copper, "quantity": r.qty, "sold_per_day_milli": r.sold_per_day_milli});
            assert_eq!(&is, want);
        }
    }
}

#[test]
fn scripts() {
    for case in cases()["scripts"].as_array().unwrap() {
        let t = Instant::now();
        let e = run(case["body"].as_str().unwrap()).expect_err(&case.to_string());
        assert_eq!(e.code, case["error"], "{case}: {e}");
        assert!(t.elapsed() < Duration::from_secs(5), "{case} took {:?}", t.elapsed());
    }
}

#[test]
fn sandbox_names_match_the_spec() {
    let api: Value = serde_json::from_str(include_str!("../plugins/spec/v1/api.json")).unwrap();
    for (list, want) in [("available", "~="), ("removed", "==")] {
        for name in api["sandbox"][list].as_array().unwrap() {
            let name = name.as_str().unwrap();
            run(&format!("if {name} {want} nil then host.emit(1, host.now, 1) end")).unwrap_or_else(|e| panic!("{list} {name}: {e}"));
        }
    }
}

#[test]
fn scripts_that_do_not_load() {
    let m = cases()["manifest"].to_string();
    for s in ["return {", "return {}", "return 1", "error('x')", "\u{1b}Lua"] {
        assert_eq!(Plugin::new(&m, s.into()).unwrap().check().unwrap_err().code, "bad_script", "{s}");
    }
}

#[test]
fn types_file_is_valid_luau() {
    mlua::Lua::new().load(include_str!("../plugins/spec/v1/types.luau")).exec().unwrap();
}

#[test]
fn example_plugin_reports_invented_prices() {
    let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("plugins/example");
    let got = Plugin::load(&dir).unwrap().fetch(&MarketSelection::default(), 1_798_139_743, &Replies::Recorded(dir.join("recordings"))).unwrap();
    assert_eq!((got.rows.len(), got.bad_rows, got.requests), (3, 0, 1));
    assert_eq!(got.rows.iter().map(|r| r.copper).collect::<Vec<_>>(), [120, 125, 900]);
}

struct Seen {
    connection: usize,
    head: String,
    at: Instant,
}

type Log = Arc<Mutex<Vec<Seen>>>;

/// A web server that keeps connections open and records each request. Each path has its own behavior.
fn serve() -> (u16, Log) {
    use std::io::{BufRead, BufReader, Write};
    let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let port = l.local_addr().unwrap().port();
    let log = Log::default();
    let all = log.clone();
    std::thread::spawn(move || {
        for (connection, s) in l.incoming().enumerate() {
            let log = all.clone();
            std::thread::spawn(move || {
                let mut s = s.unwrap();
                let mut r = BufReader::new(s.try_clone().unwrap());
                loop {
                    let mut head = String::new();
                    while !head.ends_with("\r\n\r\n") {
                        if r.read_line(&mut head).unwrap_or(0) == 0 { return; }
                    }
                    let head = head.to_lowercase();
                    log.lock().unwrap().push(Seen { connection, head: head.clone(), at: Instant::now() });
                    let say = |status: &str, extra: &str, b: &str| format!("HTTP/1.1 {status}\r\n{extra}Content-Length: {}\r\n\r\n{b}", b.len());
                    let to = |u: &str| say("302 Found", &format!("Location: {u}\r\n"), "moved");
                    let good = "{\"id\":25,\"none\":null}";
                    let reply = match head.split(' ').nth(1).unwrap_or("").split('?').next().unwrap() {
                        "/good" => say("200 OK", "", good),
                        "/tagged" if head.contains("if-none-match: \"v1\"") => "HTTP/1.1 304 Not Modified\r\n\r\n".into(),
                        "/tagged" => say("200 OK", "ETag: \"v1\"\r\n", good),
                        "/private" => say("200 OK", "ETag: \"v1\"\r\nCache-Control: no-store\r\n", good),
                        "/busy" => say("429 Too Many Requests", "Retry-After: 7200\r\n", ""),
                        "/busy-date" => say("503 Service Unavailable", "Retry-After: Fri, 31 Dec 2100 23:59:59 GMT\r\n", ""),
                        "/busy-plain" => say("429 Too Many Requests", "", ""),
                        "/moved" => to("/good"),
                        "/away" => to("https://other.invalid/good"),
                        "/plain" => to("http://example.invalid/good"),
                        "/loop" => to("/loop"),
                        "/big" => say("200 OK", "", &format!("\"{}\"", "x".repeat(2 * 1024 * 1024))),
                        "/text" => say("200 OK", "", "not json"),
                        "/late" => { std::thread::sleep(Duration::from_millis(500)); say("200 OK", "", good) }
                        "/slow" => { std::thread::sleep(Duration::from_secs(3)); say("200 OK", "", "{}") }
                        _ => say("500 No", "", ""),
                    };
                    if s.write_all(reply.as_bytes()).is_err() { return; }
                }
            });
        }
    });
    (port, log)
}

/// A plugin for the test server. `get` in the body asks for a path.
fn web_plugin(port: u16, body: &str) -> Plugin {
    let script = format!("return {{ fetch = function(market, host) local function get(p) return host.get_json('http://127.0.0.1:{port}' .. p, {{ a = 1 }}) end {body} end }}");
    let mut p = Plugin::new(&cases()["manifest"].to_string(), script).unwrap();
    p.local = Some(port);
    p.limits.reply_mb = 1;
    p.limits.reply_seconds = 1;
    p.limits.request_spacing_ms = 0;
    // Shorter than the slow reply and the pause: waiting must not count as script time.
    p.limits.script_seconds = 0.2;
    p
}

fn session(p: &Plugin, cache: Option<PathBuf>) -> Rc<RefCell<Session>> {
    Rc::new(RefCell::new(Session::new(p.hosts(), p.limits, cache).unwrap()))
}

fn go(p: &Plugin, s: &Rc<RefCell<Session>>) -> Result<usize, String> {
    p.fetch(&MarketSelection::default(), 1_798_139_743, &Replies::Live(s.clone())).map(|f| f.rows.len()).map_err(|e| e.code)
}

#[test]
fn web_limits_hold_against_a_real_server() {
    let (port, _) = serve();
    let get = |path: &str| {
        let p = web_plugin(port, &format!("local r = get('{path}') for _ = 1, 1e5 do end if r.none == host.null then host.emit(r.id, host.now, 1) end"));
        go(&p, &session(&p, None))
    };
    for path in ["/good", "/moved", "/late"] {
        assert_eq!(get(path), Ok(1), "{path}");
    }
    for (path, code) in [("/away", "blocked_host"), ("/plain", "blocked_host"), ("/loop", "http_error"), ("/big", "too_large"),
        ("/text", "bad_json"), ("/slow", "http_error"), ("/missing", "http_error"), ("/busy", "rate_limited")] {
        assert_eq!(get(path), Err(code.to_string()), "{path}");
    }
}

const TWO: &str = "local r = get('/good') get('/moved') host.emit(r.id, host.now, 1)";

#[test]
fn a_sync_uses_one_connection_with_pauses_and_no_repeats() {
    let (port, log) = serve();
    let mut p = web_plugin(port, TWO);
    p.limits.request_spacing_ms = 300;
    let s = session(&p, None);
    // Two markets in one sync.
    assert_eq!((go(&p, &s), go(&p, &s)), (Ok(1), Ok(1)));
    let log = log.lock().unwrap();
    // /good, /moved and its redirect. The second market needs no request.
    assert_eq!(log.len(), 3);
    assert!(log.iter().all(|r| r.connection == log[0].connection), "more than one connection");
    for w in log.windows(2) {
        assert!(w[1].at - w[0].at >= Duration::from_millis(295), "{:?}", w[1].at - w[0].at);
    }
    assert!(log[0].head.contains("user-agent: sellthat-companion/") && log[0].head.contains("accept-encoding: gzip"));
}

#[test]
fn a_busy_source_gets_no_further_request() {
    for (path, hold) in [("/busy", Some(7200)), ("/busy-date", Some(7 * 86_400)), ("/busy-plain", None)] {
        let (port, log) = serve();
        // The plugin tries to go on.
        let p = web_plugin(port, &format!("for i = 1, 5 do pcall(get, '{path}') pcall(get, '/good') end host.emit(1, host.now, 1)"));
        let s = session(&p, None);
        assert_eq!(go(&p, &s), Ok(1));
        assert_eq!(log.lock().unwrap().len(), 1, "{path}");
        let s = s.borrow();
        assert!(s.told_to_wait);
        let left = s.not_before.map(|t| (t - Instant::now()).as_secs());
        assert_eq!(left.map(|x| x + 1), hold, "{path}");
    }
}

#[test]
fn errors_are_not_retried_and_a_sync_has_a_request_limit() {
    let (port, log) = serve();
    let p = web_plugin(port, "get('/missing')");
    assert_eq!(go(&p, &session(&p, None)), Err("http_error".into()));
    assert_eq!(log.lock().unwrap().len(), 1);
    let mut p = web_plugin(port, TWO);
    p.limits.sync_requests = 2;
    // The redirect is the third request.
    assert_eq!(go(&p, &session(&p, None)), Err("too_many_requests".into()));
    assert_eq!(log.lock().unwrap().len(), 3);
}

#[test]
fn unchanged_replies_are_not_downloaded_again() {
    let dir = std::env::temp_dir().join(format!("sellthat-cache-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    let (port, log) = serve();
    let p = web_plugin(port, "local r = get('/tagged') get('/private') host.emit(r.id, host.now, 1)");
    for _ in 0..2 {
        assert_eq!(go(&p, &session(&p, Some(dir.clone()))), Ok(1));
    }
    let asked: Vec<bool> = log.lock().unwrap().iter().map(|r| r.head.contains("if-none-match")).collect();
    assert_eq!(asked, [false, false, true, false]);
    assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 1);
    trim_cache(&dir, 0);
    assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 0);
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn row_limit_stops_the_script() {
    let mut p = Plugin::new(&cases()["manifest"].to_string(), "return { fetch = function(m, host) while true do host.emit(1, host.now, 1) end end }".into()).unwrap();
    p.limits.rows = 1000;
    assert_eq!(p.fetch(&MarketSelection::default(), 1_798_139_743, &Replies::Recorded("none".into())).unwrap_err().code, "too_many_rows");
}

//! Parses `WTF/Account/<ACCOUNT>/SavedVariables/SellThat.lua` and exports realized ledger
//! postings and daily gold-by-source history to CSV or TSV for spreadsheet analysis.

use crate::paths::write_bytes_atomic;
use anyhow::{anyhow, bail, Context, Result};
use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};

const MAX_PARSE_DEPTH: usize = 64;

/// Output delimiter format for Finance exports.
#[derive(Debug, Clone, Copy, PartialEq, Eq, clap::ValueEnum)]
pub enum ExportFormat {
    Csv,
    Tsv,
}

impl ExportFormat {
    pub fn sep(&self) -> char {
        match self {
            ExportFormat::Csv => ',',
            ExportFormat::Tsv => '\t',
        }
    }

    pub fn ext(&self) -> &'static str {
        match self {
            ExportFormat::Csv => "csv",
            ExportFormat::Tsv => "tsv",
        }
    }

    pub fn label(&self) -> &'static str {
        match self {
            ExportFormat::Csv => "CSV (.csv)",
            ExportFormat::Tsv => "TSV (.tsv)",
        }
    }
}

/// Which dataset(s) to export from `SellThat.lua`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, clap::ValueEnum)]
pub enum ExportKind {
    All,
    Ledger,
    Gold,
}

/// Summary returned after writing export file(s).
#[derive(Debug, Clone)]
pub struct ExportSummary {
    pub ledger_rows: usize,
    pub gold_rows: usize,
    pub files: Vec<PathBuf>,
}

const MONEY_SOURCES: [&str; 12] = [
    "quest",
    "ahSale",
    "ahBuy",
    "ahFee",
    "vendorSale",
    "vendorBuy",
    "loot",
    "mail",
    "repair",
    "flight",
    "training",
    "other",
];

// ---- Minimal Lua SavedVariables value & parser ----------------------------------------------------

#[derive(Debug, Clone, PartialEq)]
pub enum LuaVal {
    Nil,
    Bool(bool),
    Num(f64),
    Str(String),
    Table(LuaTable),
}

#[derive(Debug, Clone, Default, PartialEq)]
pub struct LuaTable {
    pub map: BTreeMap<LuaKey, LuaVal>,
    pub array: Vec<LuaVal>,
}

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub enum LuaKey {
    Int(i64),
    Str(String),
}

impl LuaVal {
    fn as_table(&self) -> Option<&LuaTable> {
        match self {
            LuaVal::Table(t) => Some(t),
            _ => None,
        }
    }

    fn as_str(&self) -> Option<&str> {
        match self {
            LuaVal::Str(s) => Some(s.as_str()),
            _ => None,
        }
    }

    fn as_i64(&self) -> Option<i64> {
        match self {
            LuaVal::Num(n) if n.is_finite() => {
                let t = n.trunc();
                if t >= (i64::MIN as f64) && t < (i64::MAX as f64) {
                    Some(t as i64)
                } else {
                    None
                }
            }
            _ => None,
        }
    }

    fn as_bool(&self) -> Option<bool> {
        match self {
            LuaVal::Bool(b) => Some(*b),
            _ => None,
        }
    }
}

impl LuaTable {
    fn get_str(&self, key: &str) -> Option<&LuaVal> {
        self.map.get(&LuaKey::Str(key.to_string()))
    }

    /// Iterates array elements in order, plus integer-keyed entries sorted by key.
    fn iter_list(&self) -> Vec<&LuaVal> {
        let mut out: Vec<&LuaVal> = self.array.iter().collect();
        for (k, v) in &self.map {
            if matches!(k, LuaKey::Int(_)) {
                out.push(v);
            }
        }
        out
    }
}

struct Parser<'a> {
    bytes: &'a [u8],
    pos: usize,
}

impl<'a> Parser<'a> {
    fn new(src: &'a str) -> Self {
        Self {
            bytes: src.as_bytes(),
            pos: 0,
        }
    }

    fn peek(&self) -> Option<u8> {
        self.bytes.get(self.pos).copied()
    }

    fn peek_at(&self, offset: usize) -> Option<u8> {
        self.bytes.get(self.pos + offset).copied()
    }

    /// Checks whether `self.pos` starts a Lua long bracket `[=[` (`[` followed by `0+` `=` and `[`).
    /// Returns the number of `=` signs if matched.
    fn match_long_bracket_open(&self) -> Option<usize> {
        if self.peek() != Some(b'[') {
            return None;
        }
        let mut eqs = 0usize;
        while self.peek_at(1 + eqs) == Some(b'=') {
            eqs += 1;
        }
        if self.peek_at(1 + eqs) == Some(b'[') {
            Some(eqs)
        } else {
            None
        }
    }

    fn consume_long_bracket(&mut self, eqs: usize) -> Result<String> {
        // Consume opening `[==[`
        self.pos += 2 + eqs;
        if self.peek() == Some(b'\r') && self.peek_at(1) == Some(b'\n') {
            self.pos += 2;
        } else if self.peek() == Some(b'\n') {
            self.pos += 1;
        }
        let start = self.pos;
        while self.pos < self.bytes.len() {
            if self.bytes[self.pos] == b']' {
                let mut ok = true;
                for i in 0..eqs {
                    if self.peek_at(1 + i) != Some(b'=') {
                        ok = false;
                        break;
                    }
                }
                if ok && self.peek_at(1 + eqs) == Some(b']') {
                    let slice = &self.bytes[start..self.pos];
                    self.pos += 2 + eqs;
                    return Ok(String::from_utf8_lossy(slice).into_owned());
                }
            }
            self.pos += 1;
        }
        bail!("unterminated Lua long bracket literal")
    }

    fn skip_ws_and_comments(&mut self) {
        loop {
            while let Some(b) = self.peek() {
                if b.is_ascii_whitespace() {
                    self.pos += 1;
                } else {
                    break;
                }
            }
            if self.pos + 1 < self.bytes.len()
                && self.bytes[self.pos] == b'-'
                && self.bytes[self.pos + 1] == b'-'
            {
                self.pos += 2;
                if let Some(eqs) = self.match_long_bracket_open() {
                    if self.consume_long_bracket(eqs).is_err() {
                        self.pos = self.bytes.len();
                    }
                } else {
                    while let Some(b) = self.peek() {
                        self.pos += 1;
                        if b == b'\n' {
                            break;
                        }
                    }
                }
            } else {
                break;
            }
        }
    }

    fn expect_byte(&mut self, ch: u8) -> Result<()> {
        self.skip_ws_and_comments();
        match self.peek() {
            Some(b) if b == ch => {
                self.pos += 1;
                Ok(())
            }
            other => bail!(
                "expected '{}' at byte {}, found {:?}",
                ch as char,
                self.pos,
                other.map(|c| c as char)
            ),
        }
    }

    fn parse_ident(&mut self) -> Result<String> {
        self.skip_ws_and_comments();
        let start = self.pos;
        while let Some(b) = self.peek() {
            if b.is_ascii_alphanumeric() || b == b'_' {
                self.pos += 1;
            } else {
                break;
            }
        }
        if self.pos == start {
            bail!("expected identifier at byte {}", self.pos);
        }
        Ok(std::str::from_utf8(&self.bytes[start..self.pos])?.to_string())
    }

    fn parse_string(&mut self) -> Result<String> {
        self.skip_ws_and_comments();
        let quote = self
            .peek()
            .ok_or_else(|| anyhow!("unexpected EOF in string"))?;
        if quote != b'"' && quote != b'\'' {
            bail!("expected quote at byte {}", self.pos);
        }
        self.pos += 1;
        let mut out = Vec::new();
        while let Some(b) = self.peek() {
            self.pos += 1;
            if b == quote {
                return Ok(String::from_utf8_lossy(&out).into_owned());
            }
            if b == b'\\' {
                let esc = self
                    .peek()
                    .ok_or_else(|| anyhow!("unterminated escape in string"))?;
                self.pos += 1;
                match esc {
                    b'a' => out.push(0x07),
                    b'b' => out.push(0x08),
                    b'f' => out.push(0x0c),
                    b'n' => out.push(b'\n'),
                    b'r' => out.push(b'\r'),
                    b't' => out.push(b'\t'),
                    b'v' => out.push(0x0b),
                    b'\n' => out.push(b'\n'),
                    b'\r' => {
                        if self.peek() == Some(b'\n') {
                            self.pos += 1;
                        }
                        out.push(b'\n');
                    }
                    b'\\' => out.push(b'\\'),
                    b'"' => out.push(b'"'),
                    b'\'' => out.push(b'\''),
                    d if d.is_ascii_digit() => {
                        let mut val: u32 = (d - b'0') as u32;
                        for _ in 0..2 {
                            if let Some(nd) = self.peek() {
                                if nd.is_ascii_digit() {
                                    self.pos += 1;
                                    val = val * 10 + (nd - b'0') as u32;
                                } else {
                                    break;
                                }
                            }
                        }
                        out.push((val & 0xff) as u8);
                    }
                    other => out.push(other),
                }
            } else {
                out.push(b);
            }
        }
        bail!("unterminated string literal");
    }

    fn parse_number(&mut self) -> Result<f64> {
        self.skip_ws_and_comments();
        let start = self.pos;
        if matches!(self.peek(), Some(b'-' | b'+')) {
            self.pos += 1;
        }
        while let Some(b) = self.peek() {
            if b.is_ascii_alphanumeric() || b == b'.' || b == b'+' || b == b'-' {
                // Stop before a trailing '-' that starts a comment `--`
                if b == b'-'
                    && self.pos + 1 < self.bytes.len()
                    && self.bytes[self.pos + 1] == b'-'
                {
                    break;
                }
                // Only allow '+'/'-' right after e/E
                if (b == b'+' || b == b'-') && self.pos > start {
                    let prev = self.bytes[self.pos - 1];
                    if prev != b'e' && prev != b'E' {
                        break;
                    }
                }
                self.pos += 1;
            } else {
                break;
            }
        }
        let s = std::str::from_utf8(&self.bytes[start..self.pos])?;
        s.parse::<f64>()
            .with_context(|| format!("invalid number '{}' at byte {}", s, start))
    }

    fn parse_value_depth(&mut self, depth: usize) -> Result<LuaVal> {
        if depth > MAX_PARSE_DEPTH {
            bail!("SavedVariables nesting depth exceeds {MAX_PARSE_DEPTH}");
        }
        self.skip_ws_and_comments();
        let b = self
            .peek()
            .ok_or_else(|| anyhow!("unexpected EOF while parsing value"))?;
        match b {
            b'{' => self.parse_table_depth(depth + 1, None).map(LuaVal::Table),
            b'"' | b'\'' => self.parse_string().map(LuaVal::Str),
            b'[' if self.match_long_bracket_open().is_some() => {
                let eqs = self.match_long_bracket_open().unwrap();
                self.consume_long_bracket(eqs).map(LuaVal::Str)
            }
            b'-' | b'+' | b'0'..=b'9' => self.parse_number().map(LuaVal::Num),
            b'.' if self.peek_at(1).map_or(false, |d| d.is_ascii_digit()) => {
                self.parse_number().map(LuaVal::Num)
            }
            _ => {
                let ident = self.parse_ident()?;
                match ident.as_str() {
                    "true" => Ok(LuaVal::Bool(true)),
                    "false" => Ok(LuaVal::Bool(false)),
                    "nil" => Ok(LuaVal::Nil),
                    other => bail!("unexpected identifier '{}' at byte {}", other, self.pos),
                }
            }
        }
    }

    /// Skips one valid Lua value without allocating `LuaTable` / `String` structures (fast-path for `markets`/`names`/`log`).
    fn skip_value_depth(&mut self, depth: usize) -> Result<()> {
        if depth > MAX_PARSE_DEPTH {
            bail!("SavedVariables nesting depth exceeds {MAX_PARSE_DEPTH}");
        }
        self.skip_ws_and_comments();
        let b = self
            .peek()
            .ok_or_else(|| anyhow!("unexpected EOF while skipping value"))?;
        match b {
            b'{' => {
                self.pos += 1;
                loop {
                    self.skip_ws_and_comments();
                    if self.peek() == Some(b'}') {
                        self.pos += 1;
                        return Ok(());
                    }
                    match self.peek() {
                        Some(b'[') if self.match_long_bracket_open().is_none() => {
                            self.pos += 1;
                            self.skip_value_depth(depth + 1)?;
                            self.expect_byte(b']')?;
                            self.expect_byte(b'=')?;
                            self.skip_value_depth(depth + 1)?;
                        }
                        Some(ch) if ch.is_ascii_alphabetic() || ch == b'_' => {
                            let saved = self.pos;
                            let _ = self.parse_ident()?;
                            self.skip_ws_and_comments();
                            if self.peek() == Some(b'=') {
                                self.pos += 1;
                                self.skip_value_depth(depth + 1)?;
                            } else {
                                self.pos = saved;
                                self.skip_value_depth(depth + 1)?;
                            }
                        }
                        Some(_) => {
                            self.skip_value_depth(depth + 1)?;
                        }
                        None => bail!("unterminated table"),
                    }
                    self.skip_ws_and_comments();
                    if matches!(self.peek(), Some(b',' | b';')) {
                        self.pos += 1;
                    }
                }
            }
            b'"' | b'\'' => {
                let quote = b;
                self.pos += 1;
                while let Some(c) = self.peek() {
                    self.pos += 1;
                    if c == quote {
                        return Ok(());
                    }
                    if c == b'\\' {
                        if self.peek().is_none() {
                            bail!("unterminated escape in string");
                        }
                        self.pos += 1;
                    }
                }
                bail!("unterminated string literal")
            }
            b'[' if self.match_long_bracket_open().is_some() => {
                let eqs = self.match_long_bracket_open().unwrap();
                let _ = self.consume_long_bracket(eqs)?;
                Ok(())
            }
            b'-' | b'+' | b'0'..=b'9' => {
                let _ = self.parse_number()?;
                Ok(())
            }
            b'.' if self.peek_at(1).map_or(false, |d| d.is_ascii_digit()) => {
                let _ = self.parse_number()?;
                Ok(())
            }
            _ => {
                let ident = self.parse_ident()?;
                match ident.as_str() {
                    "true" | "false" | "nil" => Ok(()),
                    other => bail!("unexpected identifier '{}' at byte {}", other, self.pos),
                }
            }
        }
    }

    fn parse_table_depth(&mut self, depth: usize, keep_str_keys: Option<&[&str]>) -> Result<LuaTable> {
        if depth > MAX_PARSE_DEPTH {
            bail!("SavedVariables nesting depth exceeds {MAX_PARSE_DEPTH}");
        }
        self.expect_byte(b'{')?;
        let mut tbl = LuaTable::default();
        loop {
            self.skip_ws_and_comments();
            if self.peek() == Some(b'}') {
                self.pos += 1;
                return Ok(tbl);
            }
            match self.peek() {
                Some(b'[') if self.match_long_bracket_open().is_none() => {
                    self.pos += 1;
                    let key_val = self.parse_value_depth(depth + 1)?;
                    self.expect_byte(b']')?;
                    self.expect_byte(b'=')?;
                    let should_keep = match (&key_val, keep_str_keys) {
                        (_, None) => true,
                        (LuaVal::Str(s), Some(allowed)) => allowed.contains(&s.as_str()),
                        _ => false,
                    };
                    if should_keep {
                        let val = self.parse_value_depth(depth + 1)?;
                        let key = match key_val {
                            LuaVal::Str(s) => Some(LuaKey::Str(s)),
                            LuaVal::Num(n) => LuaVal::Num(n).as_i64().map(LuaKey::Int),
                            _ => None,
                        };
                        if let Some(k) = key {
                            tbl.map.insert(k, val);
                        }
                    } else {
                        self.skip_value_depth(depth + 1)?;
                    }
                }
                Some(b) if b.is_ascii_alphabetic() || b == b'_' => {
                    let saved = self.pos;
                    let ident = self.parse_ident()?;
                    self.skip_ws_and_comments();
                    if self.peek() == Some(b'=') {
                        self.pos += 1;
                        let should_keep = keep_str_keys.map_or(true, |a| a.contains(&ident.as_str()));
                        if should_keep {
                            let val = self.parse_value_depth(depth + 1)?;
                            tbl.map.insert(LuaKey::Str(ident), val);
                        } else {
                            self.skip_value_depth(depth + 1)?;
                        }
                    } else {
                        self.pos = saved;
                        if keep_str_keys.is_none() {
                            let val = self.parse_value_depth(depth + 1)?;
                            tbl.array.push(val);
                        } else {
                            self.skip_value_depth(depth + 1)?;
                        }
                    }
                }
                Some(_) => {
                    if keep_str_keys.is_none() {
                        let val = self.parse_value_depth(depth + 1)?;
                        tbl.array.push(val);
                    } else {
                        self.skip_value_depth(depth + 1)?;
                    }
                }
                None => bail!("unterminated table"),
            }
            self.skip_ws_and_comments();
            if matches!(self.peek(), Some(b',' | b';')) {
                self.pos += 1;
            }
        }
    }

    fn parse_saved_var(&mut self, target_name: &str, keep_top_keys: Option<&[&str]>) -> Result<LuaTable> {
        loop {
            self.skip_ws_and_comments();
            if self.pos >= self.bytes.len() {
                bail!("SavedVariables table '{}' not found", target_name);
            }
            let name = self.parse_ident()?;
            self.expect_byte(b'=')?;
            if name == target_name {
                self.skip_ws_and_comments();
                if self.peek() != Some(b'{') {
                    bail!("'{}' is not a Lua table", target_name);
                }
                return self.parse_table_depth(1, keep_top_keys);
            }
            self.skip_value_depth(1)?;
            self.skip_ws_and_comments();
            if self.peek() == Some(b';') {
                self.pos += 1;
            }
        }
    }
}

/// Parses `SellThatDB` from the contents of `SavedVariables/SellThat.lua`.
#[allow(dead_code)]
pub fn parse_sellthat_db(lua_source: &str) -> Result<LuaTable> {
    let mut p = Parser::new(lua_source);
    p.parse_saved_var("SellThatDB", None)
}

/// Fast-path parser for Finance exports: materializes only `ledger` and `money` from `SellThatDB`,
/// skipping `markets` (8,000+ price histories), `names`, `lots`, `inventory`, and `log`.
pub fn parse_sellthat_finance_db(lua_source: &str) -> Result<LuaTable> {
    let mut p = Parser::new(lua_source);
    p.parse_saved_var("SellThatDB", Some(&["ledger", "money"]))
}

// ---- CSV / TSV formatting (with spreadsheet formula-injection protection) ------------------------

enum Cell {
    Raw(String),
    Text(String),
}

fn sanitize_formula_text(val: &str) -> String {
    if matches!(
        val.bytes().next(),
        Some(b'=' | b'+' | b'-' | b'@' | b'\t' | b'\r')
    ) {
        format!("'{val}")
    } else {
        val.to_string()
    }
}

fn escape_cell(val: &str, sep: char) -> String {
    if val.contains(sep) || val.contains('"') || val.contains('\n') || val.contains('\r') {
        format!("\"{}\"", val.replace('"', "\"\""))
    } else {
        val.to_string()
    }
}

fn push_cells(out: &mut String, cols: &[Cell], sep: char) {
    for (idx, c) in cols.iter().enumerate() {
        if idx > 0 {
            out.push(sep);
        }
        match c {
            Cell::Raw(s) => out.push_str(&escape_cell(s, sep)),
            Cell::Text(s) => out.push_str(&escape_cell(&sanitize_formula_text(s), sep)),
        }
    }
    out.push('\n');
}

fn push_headers(out: &mut String, headers: &[&str], sep: char) {
    for (idx, h) in headers.iter().enumerate() {
        if idx > 0 {
            out.push(sep);
        }
        out.push_str(&escape_cell(h, sep));
    }
    out.push('\n');
}

/// Converts SellThat's UTC day (`floor(unix_ts / 86400)`) to `YYYY-MM-DD` (Howard Hinnant's algorithm).
pub fn utc_day_to_iso(days_since_epoch: i64) -> String {
    let clamped = days_since_epoch.clamp(-365_242_500, 365_242_500);
    let z = clamped + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365;
    let y = (yoe as i64) + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = if m <= 2 { y + 1 } else { y };
    format!("{:04}-{:02}-{:02}", year, m, d)
}

fn opt_i64(t: &LuaTable, key: &str) -> Cell {
    Cell::Raw(
        t.get_str(key)
            .and_then(LuaVal::as_i64)
            .map(|n| n.to_string())
            .unwrap_or_default(),
    )
}

fn opt_str(t: &LuaTable, key: &str) -> Cell {
    Cell::Text(
        t.get_str(key)
            .and_then(LuaVal::as_str)
            .unwrap_or_default()
            .to_string(),
    )
}

/// Renders `SellThatDB.ledger.postings` into CSV or TSV. Returns `(content, row_count)`.
pub fn render_ledger(db: &LuaTable, format: ExportFormat) -> (String, usize) {
    let sep = format.sep();
    let mut out = String::new();
    let headers = [
        "id",
        "status",
        "item_id",
        "item_name",
        "qty",
        "owner",
        "house",
        "flip",
        "posted_at",
        "sold_at",
        "finish_day",
        "finish_date_utc",
        "buyout_copper",
        "bid_copper",
        "basis_unit_copper",
        "basis_total_copper",
        "deposit_copper",
        "deposit_source",
        "projected_copper",
        "realized_copper",
    ];
    push_headers(&mut out, &headers, sep);

    let mut rows = 0;
    let Some(postings) = db
        .get_str("ledger")
        .and_then(LuaVal::as_table)
        .and_then(|l| l.get_str("postings"))
        .and_then(LuaVal::as_table)
    else {
        return (out, 0);
    };

    for entry in postings.iter_list() {
        let Some(p) = entry.as_table() else {
            continue;
        };
        let finish_day = p.get_str("day").and_then(LuaVal::as_i64);
        let flip = if p.get_str("flip").and_then(LuaVal::as_bool).unwrap_or(false) {
            "true"
        } else {
            "false"
        };
        let cols = [
            opt_i64(p, "id"),
            opt_str(p, "status"),
            opt_i64(p, "itemID"),
            opt_str(p, "itemName"),
            opt_i64(p, "qty"),
            opt_str(p, "owner"),
            opt_str(p, "house"),
            Cell::Raw(flip.to_string()),
            opt_i64(p, "time"),
            opt_i64(p, "soldTime"),
            Cell::Raw(finish_day.map(|d| d.to_string()).unwrap_or_default()),
            Cell::Raw(finish_day.map(utc_day_to_iso).unwrap_or_default()),
            opt_i64(p, "buyout"),
            opt_i64(p, "bid"),
            opt_i64(p, "basisUnit"),
            opt_i64(p, "basisTotal"),
            opt_i64(p, "deposit"),
            opt_str(p, "depositSource"),
            opt_i64(p, "projected"),
            opt_i64(p, "realized"),
        ];
        push_cells(&mut out, &cols, sep);
        rows += 1;
    }

    (out, rows)
}

/// Renders archived `SellThatDB.ledger.closed` (>90d daily summaries) into CSV or TSV when non-empty.
pub fn render_ledger_archived(db: &LuaTable, format: ExportFormat) -> (String, usize) {
    let sep = format.sep();
    let mut out = String::new();
    let headers = [
        "owner",
        "utc_day",
        "date_utc",
        "matched_count",
        "projected_copper",
        "realized_copper",
        "flip_matched_count",
        "flip_projected_copper",
        "flip_realized_copper",
        "no_number_count",
        "limited_count",
    ];
    push_headers(&mut out, &headers, sep);

    let Some(closed) = db
        .get_str("ledger")
        .and_then(LuaVal::as_table)
        .and_then(|l| l.get_str("closed"))
        .and_then(LuaVal::as_table)
    else {
        return (out, 0);
    };

    let mut rows = 0;
    for (owner_key, owner_val) in &closed.map {
        let owner_str = match owner_key {
            LuaKey::Str(s) => s.as_str(),
            LuaKey::Int(_) => continue,
        };
        let Some(days_tbl) = owner_val.as_table() else {
            continue;
        };
        for (day_key, day_val) in &days_tbl.map {
            let day_num = match day_key {
                LuaKey::Int(d) => *d,
                LuaKey::Str(s) => match s.parse::<i64>() {
                    Ok(d) => d,
                    Err(_) => continue,
                },
            };
            let Some(c) = day_val.as_table() else {
                continue;
            };
            let flip_tbl = c.get_str("flip").and_then(LuaVal::as_table);
            let cols = [
                Cell::Text(owner_str.to_string()),
                Cell::Raw(day_num.to_string()),
                Cell::Raw(utc_day_to_iso(day_num)),
                opt_i64(c, "matched"),
                opt_i64(c, "projected"),
                opt_i64(c, "realized"),
                flip_tbl.map(|f| opt_i64(f, "matched")).unwrap_or_else(|| Cell::Raw(String::new())),
                flip_tbl.map(|f| opt_i64(f, "projected")).unwrap_or_else(|| Cell::Raw(String::new())),
                flip_tbl.map(|f| opt_i64(f, "realized")).unwrap_or_else(|| Cell::Raw(String::new())),
                opt_i64(c, "noNumber"),
                opt_i64(c, "limited"),
            ];
            push_cells(&mut out, &cols, sep);
            rows += 1;
        }
    }
    (out, rows)
}

/// Renders `SellThatDB.money.chars` daily gold-by-source history into CSV or TSV. Returns `(content, row_count)`.
pub fn render_gold_by_source(db: &LuaTable, format: ExportFormat) -> (String, usize) {
    let sep = format.sep();
    let mut out = String::new();
    let mut header_strings: Vec<String> = vec![
        "character".into(),
        "realm".into(),
        "utc_day".into(),
        "date_utc".into(),
        "open_copper".into(),
        "close_copper".into(),
        "gap_copper".into(),
        "net_copper".into(),
    ];
    for s in MONEY_SOURCES {
        header_strings.push(format!("{s}_in_copper"));
        header_strings.push(format!("{s}_out_copper"));
    }
    let header_refs: Vec<&str> = header_strings.iter().map(String::as_str).collect();
    push_headers(&mut out, &header_refs, sep);

    let Some(chars) = db
        .get_str("money")
        .and_then(LuaVal::as_table)
        .and_then(|m| m.get_str("chars"))
        .and_then(LuaVal::as_table)
    else {
        return (out, 0);
    };

    let mut rows = 0;
    for (char_key, char_val) in &chars.map {
        let key_str = match char_key {
            LuaKey::Str(s) => s.as_str(),
            LuaKey::Int(_) => continue,
        };
        let Some(c) = char_val.as_table() else {
            continue;
        };
        let char_name = c.get_str("name").and_then(LuaVal::as_str).unwrap_or(key_str);
        let realm = c.get_str("realm").and_then(LuaVal::as_str).unwrap_or_default();
        let Some(days) = c.get_str("days").and_then(LuaVal::as_table) else {
            continue;
        };

        for (day_key, day_val) in &days.map {
            let day_num = match day_key {
                LuaKey::Int(d) => *d,
                LuaKey::Str(s) => match s.parse::<i64>() {
                    Ok(d) => d,
                    Err(_) => continue,
                },
            };
            let Some(d) = day_val.as_table() else {
                continue;
            };
            let open = d.get_str("o").and_then(LuaVal::as_i64).unwrap_or(0);
            let close = d.get_str("c").and_then(LuaVal::as_i64).unwrap_or(0);
            let gap = d.get_str("u").and_then(LuaVal::as_i64).unwrap_or(0);
            let net = close.saturating_sub(open);

            let in_tbl = d.get_str("i").and_then(LuaVal::as_table);
            let paid_tbl = d.get_str("p").and_then(LuaVal::as_table);

            let mut cols = Vec::with_capacity(8 + MONEY_SOURCES.len() * 2);
            cols.push(Cell::Text(char_name.to_string()));
            cols.push(Cell::Text(realm.to_string()));
            cols.push(Cell::Raw(day_num.to_string()));
            cols.push(Cell::Raw(utc_day_to_iso(day_num)));
            cols.push(Cell::Raw(open.to_string()));
            cols.push(Cell::Raw(close.to_string()));
            cols.push(Cell::Raw(gap.to_string()));
            cols.push(Cell::Raw(net.to_string()));
            for src in MONEY_SOURCES {
                let inc = in_tbl
                    .and_then(|t| t.get_str(src))
                    .and_then(LuaVal::as_i64)
                    .unwrap_or(0);
                let paid = paid_tbl
                    .and_then(|t| t.get_str(src))
                    .and_then(LuaVal::as_i64)
                    .unwrap_or(0);
                cols.push(Cell::Raw(inc.to_string()));
                cols.push(Cell::Raw(paid.to_string()));
            }
            push_cells(&mut out, &cols, sep);
            rows += 1;
        }
    }

    (out, rows)
}

/// Reads `SellThat.lua`, parses `SellThatDB`, and writes the selected CSV/TSV export file(s) into `out_dir`.
pub fn export_finance_files(
    saved_vars_path: &Path,
    out_dir: &Path,
    format: ExportFormat,
    kind: ExportKind,
) -> Result<ExportSummary> {
    let source = fs::read_to_string(saved_vars_path)
        .with_context(|| format!("read SavedVariables {}", saved_vars_path.display()))?;
    let db = parse_sellthat_finance_db(&source)
        .with_context(|| format!("parse SellThatDB from {}", saved_vars_path.display()))?;

    fs::create_dir_all(out_dir)
        .with_context(|| format!("create export directory {}", out_dir.display()))?;

    let mut summary = ExportSummary {
        ledger_rows: 0,
        gold_rows: 0,
        files: Vec::new(),
    };

    if matches!(kind, ExportKind::All | ExportKind::Ledger) {
        let (csv, count) = render_ledger(&db, format);
        let dest = out_dir.join(format!("sellthat-ledger.{}", format.ext()));
        write_bytes_atomic(&dest, csv.as_bytes())
            .with_context(|| format!("write {}", dest.display()))?;
        summary.ledger_rows = count;
        summary.files.push(dest);

        let (arch_csv, arch_count) = render_ledger_archived(&db, format);
        if arch_count > 0 {
            let arch_dest = out_dir.join(format!("sellthat-ledger-archived.{}", format.ext()));
            write_bytes_atomic(&arch_dest, arch_csv.as_bytes())
                .with_context(|| format!("write {}", arch_dest.display()))?;
            summary.files.push(arch_dest);
        }
    }

    if matches!(kind, ExportKind::All | ExportKind::Gold) {
        let (csv, count) = render_gold_by_source(&db, format);
        let dest = out_dir.join(format!("sellthat-gold-by-source.{}", format.ext()));
        write_bytes_atomic(&dest, csv.as_bytes())
            .with_context(|| format!("write {}", dest.display()))?;
        summary.gold_rows = count;
        summary.files.push(dest);
    }

    Ok(summary)
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE_SV: &str = r#"
SellThatDB = {
    ["ledger"] = {
        ["postings"] = {
            {
                ["id"] = 1,
                ["status"] = "sold",
                ["itemID"] = 2589,
                ["itemName"] = "Linen Cloth, Fine",
                ["qty"] = 20,
                ["owner"] = "Banker-Whitemane",
                ["house"] = "faction",
                ["flip"] = true,
                ["time"] = 1796785200,
                ["soldTime"] = 1796799600,
                ["day"] = 20796,
                ["buyout"] = 25000,
                ["basisUnit"] = 500,
                ["basisTotal"] = 10000,
                ["deposit"] = 150,
                ["depositSource"] = "client",
                ["projected"] = 13750,
                ["realized"] = 13750,
            },
        },
    },
    ["money"] = {
        ["chars"] = {
            ["Banker-Whitemane"] = {
                ["name"] = "Banker",
                ["realm"] = "Whitemane",
                ["bal"] = 150000,
                ["days"] = {
                    [20796] = {
                        ["o"] = 100000,
                        ["c"] = 150000,
                        ["u"] = 0,
                        ["i"] = {
                            ["ahSale"] = 60000,
                            ["quest"] = 5000,
                        },
                        ["p"] = {
                            ["ahFee"] = 3000,
                            ["repair"] = 12000,
                        },
                    },
                },
            },
        },
    },
}
"#;

    #[test]
    fn utc_day_converts_to_iso_date() {
        assert_eq!(utc_day_to_iso(0), "1970-01-01");
        assert_eq!(utc_day_to_iso(20796), "2026-12-09");
    }

    #[test]
    fn parses_saved_variables_and_exports_csv_and_tsv() {
        let db = parse_sellthat_db(SAMPLE_SV).expect("parse sample SellThatDB");

        let (ledger_csv, l_rows) = render_ledger(&db, ExportFormat::Csv);
        assert_eq!(l_rows, 1);
        assert!(ledger_csv.contains("\"Linen Cloth, Fine\""));
        assert!(ledger_csv.contains(",2026-12-09,25000,"));
        assert!(ledger_csv.contains(",13750,13750\n"));

        let (gold_tsv, g_rows) = render_gold_by_source(&db, ExportFormat::Tsv);
        assert_eq!(g_rows, 1);
        assert!(gold_tsv.starts_with("character\trealm\tutc_day\tdate_utc\topen_copper\tclose_copper\tgap_copper\tnet_copper\t"));
        assert!(gold_tsv.contains("Banker\tWhitemane\t20796\t2026-12-09\t100000\t150000\t0\t50000\t5000\t0\t60000\t0\t0\t0\t0\t3000\t"));
    }

    #[test]
    fn hardens_parser_depth_skip_fastpath_and_csv_formula_injection() {
        // Deep nesting is rejected cleanly without overflowing the thread stack.
        let deep = format!("SellThatDB = {}{}", "{".repeat(120), "}".repeat(120));
        assert!(parse_sellthat_db(&deep).is_err());

        // Block comments, long bracket strings, semicolons, fast-path skip of `markets`, and formula sanitization.
        let src = r#"
--[[ block comment { } ]]
OtherAddonDB = { ["x"] = [[raw } string]] };
SellThatDB = {
    ["markets"] = { ["default"] = { ["prices"] = { [2589] = "513b:1f4" } } },
    ["ledger"] = {
        ["postings"] = {
            {
                ["id"] = +2,
                ["status"] = "sold",
                ["itemID"] = 2589,
                ["itemName"] = "=CMD|' /C calc'!A0",
                ["qty"] = 1,
                ["projected"] = -50,
                ["realized"] = -50,
            },
        },
        ["closed"] = {
            ["Banker-Whitemane"] = {
                [20500] = { ["matched"] = 3, ["projected"] = 900, ["realized"] = 950 },
            },
        },
    },
};
"#;
        let db = parse_sellthat_finance_db(src).expect("parse with skip fast-path");
        assert!(db.get_str("markets").is_none(), "non-finance top-level keys skipped");
        let (csv, rows) = render_ledger(&db, ExportFormat::Csv);
        assert_eq!(rows, 1);
        assert!(csv.contains("'=CMD|' /C calc'!A0"), "formula prefix neutralized");
        assert!(csv.contains(",-50,-50\n"), "negative numbers preserved");

        let (arch_csv, arch_rows) = render_ledger_archived(&db, ExportFormat::Csv);
        assert_eq!(arch_rows, 1);
        assert!(arch_csv.contains("Banker-Whitemane,20500,"));
    }
}

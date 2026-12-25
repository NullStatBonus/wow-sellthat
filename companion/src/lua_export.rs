use crate::model::{AggregatedDay, MultiMarketDataset, NormalizedDataset, MAX_LUA_COPPER};
use crate::paths::{cleanup_legacy_outside_prices, write_bytes_atomic};
use anyhow::{Context, Result};
use std::fmt::Write as _;
use std::fs;
use std::path::Path;

const BIG_COPPER: u64 = 2_147_483_647;
/// Defensive upper bound on calendar-day span encoded per item (prevents multi-million-comma OOM on synthetic input).
const MAX_CALENDAR_SPAN_DAYS: u32 = 366;

fn bounded_days_slice(days: &[AggregatedDay]) -> &[AggregatedDay] {
    let Some(last_day) = days.last().map(|d| d.utc_day) else {
        return days;
    };
    let min_day = last_day.saturating_sub(MAX_CALENDAR_SPAN_DAYS);
    let start = days.partition_point(|d| d.utc_day < min_day);
    &days[start..]
}

fn write_prices_compact(out: &mut String, days: &[AggregatedDay]) -> bool {
    let slice = bounded_days_slice(days);
    if slice.is_empty() {
        return false;
    }
    let mut cur_day: Option<u32> = None;
    let mut wrote_any = false;
    for d in slice {
        if d.utc_day == 0 || d.copper == 0 || d.copper > MAX_LUA_COPPER {
            continue;
        }
        match cur_day {
            None => {
                let _ = write!(out, "{:x}:", d.utc_day);
                cur_day = Some(d.utc_day);
            }
            Some(prev) if d.utc_day <= prev => {
                // Reject duplicate or out-of-order day entries instead of shifting subsequent days forward.
                continue;
            }
            Some(mut prev) => {
                out.push(',');
                prev += 1;
                while prev < d.utc_day {
                    out.push(',');
                    prev += 1;
                }
                cur_day = Some(d.utc_day);
            }
        }
        if d.copper > BIG_COPPER {
            let _ = write!(out, "+{}", d.copper);
        } else {
            let _ = write!(out, "{:x}", d.copper);
        }
        wrote_any = true;
    }
    wrote_any
}

/// Encodes daily observations into SellThat's exact `Model/Prices.lua` compact string format:
/// `"<first_day_hex>:<copper_hex>,<copper_hex>,,..."` with `+<decimal>` for values > 2^31-1.
#[allow(dead_code)]
pub fn encode_prices_compact(days: &[AggregatedDay]) -> Option<String> {
    let mut out = String::with_capacity(days.len() * 8 + 8);
    if write_prices_compact(&mut out, days) {
        Some(out)
    } else {
        None
    }
}

fn write_lua_escaped_opts(out: &mut String, s: &str, escape_wow_pipes: bool) {
    out.push('"');
    for &b in s.as_bytes() {
        match b {
            b'\\' => out.push_str("\\\\"),
            b'"' => out.push_str("\\\""),
            b'\n' => out.push_str("\\n"),
            b'\r' => out.push_str("\\r"),
            b'\t' => out.push_str("\\t"),
            b'|' if escape_wow_pipes => out.push_str("||"),
            c if c < 0x20 || c == 0x7f => {
                // Always 3 decimal digits so a following ASCII digit never merges into the escape sequence.
                let _ = write!(out, "\\{:03}", c);
            }
            c => out.push(c as char),
        }
    }
    out.push('"');
}

fn lua_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    write_lua_escaped_opts(&mut out, s, false);
    out
}

fn sanitize_url<'a>(url: &'a str, fallback: &'a str) -> &'a str {
    let trimmed = url.trim();
    if trimmed.is_empty() {
        ""
    } else if trimmed.starts_with("https://") {
        trimmed
    } else {
        fallback
    }
}

fn render_items_table(out: &mut String, ds: &NormalizedDataset, open_prefix: &str, indent: &str) {
    out.push_str(open_prefix);
    out.push_str("{\n");
    for item in &ds.items {
        let mark = out.len();
        let _ = write!(out, "{indent}  [{}] = {{ p = \"", item.item_id);
        if !write_prices_compact(out, &item.days) {
            out.truncate(mark);
            continue;
        }
        out.push_str("\", s = \"");
        for (idx, s) in item.sources.iter().enumerate() {
            if idx > 0 {
                out.push(',');
            }
            out.push_str(s.code());
        }
        out.push('"');
        if let Some(q) = item.latest_qty {
            let _ = write!(out, ", q = {q}");
        }
        if let Some(spd) = item.sold_per_day_milli {
            let _ = write!(out, ", spd = {spd}");
        }
        out.push_str(" },\n");
    }
    out.push_str(indent);
    out.push('}');
}

fn render_dataset_meta(out: &mut String, ds: &NormalizedDataset, indent: &str) {
    let _ = writeln!(out, "{indent}generatedAt = {},", ds.generated_at);
    let _ = write!(out, "{indent}market = {{ flavor = ");
    write_lua_escaped_opts(out, ds.market.flavor.as_str(), false);
    out.push_str(", region = ");
    write_lua_escaped_opts(out, ds.market.region.as_str(), false);
    out.push_str(", ruleset = ");
    write_lua_escaped_opts(out, ds.market.ruleset.key(), false);
    out.push_str(", realm = ");
    if let Some(r) = ds.market.realm.as_deref() {
        write_lua_escaped_opts(out, r, true);
    } else {
        out.push_str("nil");
    }
    out.push_str(", faction = ");
    write_lua_escaped_opts(out, ds.market.faction.as_str(), false);
    out.push_str(", key = ");
    write_lua_escaped_opts(out, &ds.market.market_key(), true);
    out.push_str(", label = ");
    write_lua_escaped_opts(out, &ds.market.display_label(), true);
    out.push_str(" },\n");

    let _ = writeln!(
        out,
        "{indent}stats = {{ items = {}, overlapCells = {}, rejectedOutliers = {} }},",
        ds.items.len(),
        ds.overlap_cells,
        ds.rejected_outliers
    );

    let _ = writeln!(out, "{indent}sources = {{");
    for s in &ds.sources {
        let safe_url = sanitize_url(&s.url, "");
        let _ = write!(out, "{indent}  {{ code = ");
        write_lua_escaped_opts(out, &s.code, false);
        out.push_str(", name = ");
        write_lua_escaped_opts(out, &s.name, true);
        out.push_str(", credit = ");
        write_lua_escaped_opts(out, &s.credit, true);
        out.push_str(", url = ");
        write_lua_escaped_opts(out, safe_url, false);
        let _ = write!(
            out,
            ", fetchedAt = {}, items = {}, points = {}, status = ",
            s.fetched_at, s.item_count, s.observation_count
        );
        write_lua_escaped_opts(out, &s.status, true);
        out.push_str(" },\n");
    }
    let _ = writeln!(out, "{indent}}},");
}

fn render_dataset_body(out: &mut String, ds: &NormalizedDataset, indent: &str, items_ref: Option<&str>) {
    render_dataset_meta(out, ds, indent);
    if let Some(var_name) = items_ref {
        let _ = writeln!(out, "{indent}items = {var_name},");
    } else {
        let prefix = format!("{indent}items = ");
        render_items_table(out, ds, &prefix, indent);
        out.push_str(",\n");
    }
}

fn append_global_registration(out: &mut String) {
    out.push_str("if type(ns) == \"table\" then ns.OutsideData = data end\n");
    out.push_str("if type(_G.SellThat_OutsideData) ~= \"table\" or (_G.SellThat_OutsideData.generatedAt or 0) <= (data.generatedAt or 0) then\n");
    out.push_str("  _G.SellThat_OutsideData = data\n");
    out.push_str("end\n");
}

/// Renders a single normalized dataset as a Lua file that sets `_G.SellThat_OutsideData` (for `SellThat_Data`)
/// and `ns.OutsideData` (for backwards compatibility when placed in `SellThat/Data/`).
pub fn render_lua(ds: &NormalizedDataset) -> String {
    let mut out = String::with_capacity(ds.items.len() * 64 + 2048);
    out.push_str("-- Generated by SellThat Companion. Do not edit by hand.\n");
    out.push_str("-- Loaded automatically by SellThat_Data on login or /reload (never overwritten by SellThat updates).\n");
    out.push_str("local _, ns = ...\n");
    out.push_str("local data = {\n");
    out.push_str("  schema = 1,\n");
    render_dataset_body(&mut out, ds, "  ", None);
    out.push_str("}\n");
    append_global_registration(&mut out);
    out
}

/// Renders one or more market datasets into a single `OutsidePrices.lua`.
/// Single-market exports stay `schema = 1`; multi-market exports use `schema = 2` with a `markets` map
/// while sharing `primary_items` by Lua table reference (zero duplication between top-level and `markets`).
pub fn render_lua_multi(multi: &MultiMarketDataset) -> String {
    if multi.markets.len() == 1 {
        return render_lua(&multi.markets[0]);
    }
    let total_items: usize = multi.markets.iter().map(|m| m.items.len()).sum();
    let mut out = String::with_capacity(total_items * 64 + 4096);
    out.push_str("-- Generated by SellThat Companion. Do not edit by hand.\n");
    out.push_str("-- Loaded automatically by SellThat_Data on login or /reload (never overwritten by SellThat updates).\n");
    out.push_str("local _, ns = ...\n");
    if let Some(primary) = multi.markets.first() {
        render_items_table(&mut out, primary, "local primary_items = ", "");
        out.push('\n');
    }
    out.push_str("local data = {\n");
    out.push_str("  schema = 2,\n");
    if let Some(primary) = multi.markets.first() {
        render_dataset_body(&mut out, primary, "  ", Some("primary_items"));
    } else {
        let _ = writeln!(out, "  generatedAt = {},", multi.generated_at);
        out.push_str("  items = {},\n");
    }
    out.push_str("  markets = {\n");
    for (idx, ds) in multi.markets.iter().enumerate() {
        let _ = writeln!(out, "    [{}] = {{", lua_escape(&ds.market.market_key()));
        let items_ref = (idx == 0).then_some("primary_items");
        render_dataset_body(&mut out, ds, "      ", items_ref);
        out.push_str("    },\n");
    }
    out.push_str("  },\n");
    out.push_str("}\n");
    append_global_registration(&mut out);
    out
}

const SELLTHAT_DATA_TOC_VANILLA: &str = "\
## Interface: 11509
## Title: SellThat Data
## Notes: Market price, supply, and sale-speed data synced by SellThat Companion. Survives SellThat addon updates.
## Version: 1.0.0
## Author: NullStatBonus

OutsidePrices.lua
";

const SELLTHAT_DATA_TOC_CAMELOT: &str = "\
## Interface: 16001
## Title: SellThat Data
## Notes: Market price, supply, and sale-speed data synced by SellThat Companion. Survives SellThat addon updates.
## Version: 1.0.0
## Author: NullStatBonus

OutsidePrices.lua
";

fn ensure_sellthat_data_tocs(dest: &Path) -> Result<()> {
    let Some(parent) = dest.parent() else {
        return Ok(());
    };
    let is_data_addon = parent
        .file_name()
        .and_then(|n| n.to_str())
        .map(|n| n.eq_ignore_ascii_case("SellThat_Data"))
        .unwrap_or(false);
    if !is_data_addon {
        return Ok(());
    }
    for (name, expected) in [
        ("SellThat_Data_Vanilla.toc", SELLTHAT_DATA_TOC_VANILLA),
        ("SellThat_Data_Camelot.toc", SELLTHAT_DATA_TOC_CAMELOT),
    ] {
        let toc_path = parent.join(name);
        let up_to_date = fs::read_to_string(&toc_path)
            .map(|cur| cur == expected)
            .unwrap_or(false);
        if !up_to_date {
            write_bytes_atomic(&toc_path, expected.as_bytes())
                .with_context(|| format!("write {}", toc_path.display()))?;
        }
    }
    // Also clean up any stale legacy generated file in sibling `SellThat/Data/OutsidePrices.lua`.
    if let Some(addons_dir) = parent.parent() {
        let legacy = addons_dir
            .join("SellThat")
            .join("Data")
            .join("OutsidePrices.lua");
        cleanup_legacy_outside_prices(&legacy);
    }
    Ok(())
}

/// Atomically writes a single- or multi-market `OutsidePrices.lua` (write to unique `.tmp`, `sync_all`, then rename).
/// When writing into `SellThat_Data/`, ensures both Vanilla and Camelot TOC files are up to date BEFORE publishing `OutsidePrices.lua`.
pub fn write_lua_multi_atomic(multi: &MultiMarketDataset, dest: &Path) -> Result<usize> {
    let rendered = render_lua_multi(multi);
    ensure_sellthat_data_tocs(dest)?;
    write_bytes_atomic(dest, rendered.as_bytes())
        .with_context(|| format!("write {}", dest.display()))?;
    Ok(rendered.len())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::{AggregatedItem, MarketSelection, SourceId, SourceReport};

    #[test]
    fn compact_encoding_matches_sellthat_prices_lua() {
        let days = vec![
            AggregatedDay {
                utc_day: 20795, // 0x513b
                copper: 500,    // 0x1f4
                sources: vec![SourceId::Plugin],
                high_spread: false,
            },
            AggregatedDay {
                utc_day: 20797, // gap on 20796!
                copper: 3_000_000_000,
                sources: vec![SourceId::Plugin],
                high_spread: false,
            },
        ];
        assert_eq!(
            encode_prices_compact(&days).as_deref(),
            Some("513b:1f4,,+3000000000")
        );
    }

    #[test]
    fn renders_valid_lua_with_attribution() {
        let ds = NormalizedDataset {
            generated_at: 1796785200,
            market: MarketSelection::default(),
            sources: vec![SourceReport {
                id: SourceId::Plugin,
                code: "u".into(),
                name: "Example".into(),
                credit: "Data by Example".into(),
                url: "https://example.invalid".into(),
                fetched_at: 1796785200,
                market_label: "US PvE Alliance".into(),
                item_count: 1,
                observation_count: 1,
                status: "OK".into(),
            }],
            items: vec![AggregatedItem {
                item_id: 2589,
                days: vec![AggregatedDay {
                    utc_day: 20796,
                    copper: 1200,
                    sources: vec![SourceId::Plugin],
                    high_spread: false,
                }],
                sources: vec![SourceId::Plugin],
                latest_qty: Some(45),
                sold_per_day_milli: Some(320),
                }],
            overlap_cells: 0,
            rejected_outliers: 0,
        };
        let lua = render_lua(&ds);
        assert!(lua.contains("local data = {"));
        assert!(lua.contains("_G.SellThat_OutsideData = data"));
        assert!(lua.contains("ns.OutsideData = data"));
        assert!(lua.contains("Data by Example"));
        assert!(lua.contains("[2589] = { p = \"513c:4b0\", s = \"u\", q = 45, spd = 320 }"));
    }

    #[test]
    fn renders_multi_market_schema_v2_with_fallback() {
        let mut horde_market = MarketSelection::default();
        horde_market.faction = crate::model::Faction::Horde;
        let ds1 = NormalizedDataset {
            generated_at: 1796785200,
            market: MarketSelection::default(),
            sources: vec![],
            items: vec![AggregatedItem {
                item_id: 2589,
                days: vec![AggregatedDay {
                    utc_day: 20796,
                    copper: 1200,
                    sources: vec![SourceId::Plugin],
                    high_spread: false,
                }],
                sources: vec![SourceId::Plugin],
                latest_qty: None,
                sold_per_day_milli: None,
            }],
            overlap_cells: 0,
            rejected_outliers: 0,
        };
        let ds2 = NormalizedDataset {
            generated_at: 1796785200,
            market: horde_market,
            sources: vec![],
            items: vec![AggregatedItem {
                item_id: 2589,
                days: vec![AggregatedDay {
                    utc_day: 20796,
                    copper: 1500,
                    sources: vec![SourceId::Plugin],
                    high_spread: false,
                }],
                sources: vec![SourceId::Plugin],
                latest_qty: None,
                sold_per_day_milli: None,
            }],
            overlap_cells: 0,
            rejected_outliers: 0,
        };
        let multi = MultiMarketDataset {
            generated_at: 1796785200,
            markets: vec![ds1, ds2],
        };
        let lua = render_lua_multi(&multi);
        assert!(lua.contains("schema = 2,"));
        assert!(lua.contains("local primary_items = {"));
        assert!(lua.contains("items = primary_items,"));
        assert!(lua.contains("markets = {"));
        assert!(lua.contains("[\"forever-us-normal-alliance\"] = {"));
        assert!(lua.contains("[\"forever-us-normal-horde\"] = {"));
    }

    #[test]
    fn escapes_control_chars_pipes_and_bounds_huge_calendar_gaps() {
        let mut s = String::new();
        write_lua_escaped_opts(&mut s, "bad\07char|cffff0000red", true);
        assert_eq!(s, "\"bad\\0007char||cffff0000red\"");

        // Synthetic 20,000-day gap is bounded to MAX_CALENDAR_SPAN_DAYS so encoding never OOMs.
        let days = vec![
            AggregatedDay {
                utc_day: 1,
                copper: 100,
                sources: vec![SourceId::Plugin],
                high_spread: false,
            },
            AggregatedDay {
                utc_day: 20_796,
                copper: 500,
                sources: vec![SourceId::Plugin],
                high_spread: false,
            },
        ];
        assert_eq!(encode_prices_compact(&days).as_deref(), Some("513c:1f4"));
    }
}

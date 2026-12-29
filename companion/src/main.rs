#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod aggregate;
mod arbitrage;
mod backtest;
mod finance_export;
mod gui;
mod lua_export;
mod model;
mod orderbook;
mod paths;
mod plugin;
mod plugin_cli;
#[cfg(test)]
mod plugin_tests;
mod plugins;
mod radar;
mod refresh;
mod reset;
mod schedule;
mod seasonality;
mod shuffles;
mod web;

use crate::aggregate::{normalize_and_aggregate, MAX_HISTORY_DAYS};
use crate::finance_export::{export_finance_files, ExportFormat, ExportKind};
use crate::lua_export::write_lua_multi_atomic;
use crate::model::{
    Faction, Flavor, MarketSelection, MultiMarketDataset, NormalizedDataset, Region, Ruleset,
};
use crate::paths::{
    check_addons_folder, detect_default_output, detect_default_saved_vars, find_game_folder, load_config, resolve_output_path,
    switch_output_flavor,
};
use crate::model::now_unix;
use crate::plugins::{begin_sync, fetch};
use anyhow::{anyhow, Context, Result};
use clap::{Args, Parser, Subcommand};
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Duration;

#[derive(Parser)]
#[command(
    name = "sellthat-companion",
    version,
    about = "Cross-platform companion app (CLI + GUI) that syncs WoW Forever auction house prices for SellThat with a data source plugin and exports its finance history."
)]
struct Cli {
    /// Launch the visual interface explicitly.
    #[arg(long)]
    gui: bool,

    /// Without effect. Kept so that old login entries still open the window.
    #[arg(long, hide = true)]
    background: bool,

    /// Show a debug console window (on Windows) and print diagnostic logs.
    #[arg(long, global = true)]
    debug: bool,

    #[command(subcommand)]
    command: Option<Commands>,
}

#[derive(Args, Clone)]
struct SyncArgs {
    /// Game flavor (default: forever).
    #[arg(long, value_enum, default_value_t = Flavor::Forever)]
    flavor: Flavor,
    /// Region (default: us).
    #[arg(long, value_enum, default_value_t = Region::Us)]
    region: Region,
    /// Forever playstyle / ruleset (default: pve).
    #[arg(long, value_enum, default_value_t = Ruleset::Pve)]
    ruleset: Ruleset,
    /// Classic Era realm name. Kept so old scripts still parse; Classic Era has no price data.
    #[arg(long, hide = true)]
    realm: Option<String>,
    /// Auction house faction (default: alliance).
    #[arg(long, value_enum, default_value_t = Faction::Alliance)]
    faction: Faction,
    /// Explicit market spec(s) to sync in one file (repeatable, e.g. --market forever:us:pve:alliance --market forever:us:pve:horde).
    #[arg(long = "market")]
    markets: Vec<String>,
    /// Sync all market profiles saved in the Companion config file.
    #[arg(long)]
    all_profiles: bool,
    /// Output Lua path or WoW / SellThat folder.
    #[arg(short, long)]
    output: Option<PathBuf>,
    /// Maximum days of price history per item (default: 90).
    #[arg(long, default_value_t = MAX_HISTORY_DAYS)]
    max_days: usize,
}

impl Default for SyncArgs {
    fn default() -> Self {
        Self {
            flavor: Flavor::Forever,
            region: Region::Us,
            ruleset: Ruleset::Pve,
            realm: None,
            faction: Faction::Alliance,
            markets: Vec::new(),
            all_profiles: false,
            output: None,
            max_days: MAX_HISTORY_DAYS,
        }
    }
}

#[derive(Subcommand)]
enum Commands {
    /// Open the native visual interface.
    Gui,
    /// Fetch, normalize, aggregate, and export OutsidePrices.lua for SellThat.
    Sync(SyncArgs),
    /// Run background scheduled auto-sync on a fixed interval (default: 60 minutes, min: 15).
    Watch {
        /// Minutes between automatic sync runs (default: 60, minimum: 15).
        #[arg(long, default_value_t = 60)]
        interval_mins: u64,
        #[command(flatten)]
        sync: SyncArgs,
    },
    /// Export realized ledger postings and daily gold-by-source history from SellThat.lua to CSV/TSV.
    Export {
        /// Path to WTF/Account/<ACCOUNT>/SavedVariables/SellThat.lua (auto-detected when omitted).
        #[arg(short, long)]
        input: Option<PathBuf>,
        /// Directory where exported CSV/TSV files will be written (default: current directory).
        #[arg(short, long, default_value = ".")]
        out_dir: PathBuf,
        /// Output format (csv or tsv).
        #[arg(short, long, value_enum, default_value_t = ExportFormat::Csv)]
        format: ExportFormat,
        /// Which dataset(s) to export (all, ledger, or gold).
        #[arg(short, long, value_enum, default_value_t = ExportKind::All)]
        kind: ExportKind,
    },
    /// Show, check or choose the plugin that supplies market data.
    Plugins {
        /// Print the result, or a failure with its code, as JSON.
        #[arg(long, global = true)]
        json: bool,
        #[command(subcommand)]
        action: plugin_cli::PluginAction,
    },
    /// Refresh prices in the background, also when the window is closed.
    Refresh {
        /// Print the result as JSON.
        #[arg(long, global = true)]
        json: bool,
        #[command(subcommand)]
        action: refresh::RefreshAction,
    },
    /// Show metadata and attribution from an existing OutsidePrices.lua file.
    Status {
        #[arg(short, long)]
        output: Option<PathBuf>,
    },
    /// Scan a live market snapshot for qualifying flip deals using SellThat's exact rules.
    Radar {
        #[arg(long, default_value_t = 10000)]
        min_profit: u64,
        #[arg(long, default_value_t = 3000)]
        min_margin_bp: u64,
        #[command(flatten)]
        sync: SyncArgs,
    },
    /// Replay historical market data with honest fills, deposits, and separate cash vs. liquidation value.
    Backtest {
        #[arg(long, default_value_t = 10_000_000)]
        initial_gold: u64,
        #[arg(long, default_value_t = 10000)]
        min_profit: u64,
        #[arg(long, default_value_t = 3000)]
        min_margin_bp: u64,
        #[arg(long, default_value_t = 14)]
        max_hold_days: u32,
        #[command(flatten)]
        sync: SyncArgs,
    },
    /// Scan deterministic Classic/Forever crafting shuffles (bolts, bars, essences) with velocity and cut gates.
    Shuffles {
        #[arg(long, default_value_t = 1000)]
        min_profit: u64,
        #[arg(long, default_value_t = 1000)]
        min_margin_bp: u64,
        #[arg(long)]
        require_velocity: bool,
        #[command(flatten)]
        sync: SyncArgs,
    },
    /// Evaluate cross-faction Neutral AH spreads or Era stack-repacking opportunities.
    Arbitrage {
        #[arg(long, default_value_t = 10000)]
        min_profit: u64,
        #[arg(long, default_value_t = 1500)]
        min_margin_bp: u64,
        /// Optional stack listings as "price:qty,price:qty" to run Era stack-size arbitrage for --item-id.
        #[arg(long)]
        stack_listings: Option<String>,
        #[arg(long, default_value_t = 0)]
        item_id: u32,
        #[command(flatten)]
        sync: SyncArgs,
    },
    /// Check hold-out validated weekly/intraday seasonality for an item.
    Seasonality {
        #[arg(long)]
        item_id: u32,
        #[command(flatten)]
        sync: SyncArgs,
    },
    /// Market-reset scenario calculator (evaluates cost, break-even, days to clear, and deposit carry risk).
    Reset {
        /// Comma-separated "price:qty" tiers (e.g. "500:10,700:10,1000:5").
        #[arg(long)]
        listings: String,
        #[arg(long)]
        target_unit: u64,
        #[arg(long)]
        trend_unit: Option<u64>,
        #[arg(long)]
        wall_price: Option<u64>,
        #[arg(long)]
        sold_per_day_milli: Option<u32>,
        #[arg(long, default_value_t = 0)]
        deposit_per_unit: u64,
        #[arg(long)]
        neutral: bool,
    },
}

#[cfg(windows)]
mod console {
    const ATTACH_PARENT_PROCESS: u32 = 0xFFFF_FFFF;

    extern "system" {
        fn AttachConsole(dw_process_id: u32) -> i32;
        fn AllocConsole() -> i32;
        fn FreeConsole() -> i32;
    }

    pub struct ConsoleGuard {
        active: bool,
    }

    impl ConsoleGuard {
        /// On Windows release builds (`windows_subsystem = "windows"`), no console is created by default.
        /// - If `debug` is true: attach to parent console, or allocate a new one (closed automatically on drop).
        /// - If `is_cli` is true: attach to parent console so CLI subcommands print to the caller's terminal.
        pub fn setup(debug: bool, is_cli: bool) -> Self {
            if !debug && !is_cli {
                return Self { active: false };
            }
            let attached = unsafe { AttachConsole(ATTACH_PARENT_PROCESS) != 0 };
            if attached {
                return Self { active: true };
            }
            if debug {
                let allocated = unsafe { AllocConsole() != 0 };
                return Self { active: allocated };
            }
            Self { active: false }
        }
    }

    impl Drop for ConsoleGuard {
        fn drop(&mut self) {
            if self.active {
                unsafe {
                    let _ = FreeConsole();
                }
            }
        }
    }
}

#[cfg(not(windows))]
mod console {
    pub struct ConsoleGuard;
    impl ConsoleGuard {
        pub fn setup(_debug: bool, _is_cli: bool) -> Self {
            Self
        }
    }
}

fn resolve_sync_markets(args: &SyncArgs) -> Result<Vec<MarketSelection>> {
    if !args.markets.is_empty() {
        let mut out = Vec::with_capacity(args.markets.len());
        for spec in &args.markets {
            out.push(MarketSelection::parse_spec(spec)?);
        }
        return Ok(out);
    }
    if args.all_profiles {
        let cfg = load_config();
        return Ok(cfg.all_markets());
    }
    Ok(vec![MarketSelection {
        flavor: args.flavor,
        region: args.region,
        ruleset: args.ruleset,
        realm: args.realm.clone(),
        faction: args.faction,
    }])
}

/// Shown whenever a Classic Era market cannot be synced.
pub(crate) const NO_CLASSIC_ERA: &str =
    "Data source plugins cover WoW Forever only, so the Companion cannot sync Classic Era prices.";

/// Splits off the WoW Forever markets. Returns them with the number of
/// Classic Era markets skipped. Fails when none is left, so existing data files are not overwritten.
pub(crate) fn syncable_markets(
    mut markets: Vec<MarketSelection>,
) -> Result<(Vec<MarketSelection>, usize)> {
    let total = markets.len();
    markets.retain(|m| m.flavor == Flavor::Forever);
    if markets.is_empty() {
        return Err(anyhow!(NO_CLASSIC_ERA));
    }
    let skipped = total - markets.len();
    Ok((markets, skipped))
}

/// Whether the data file `text` lists prices for the market `key`. A market written with no items has none.
fn has_prices(text: &str, key: &str) -> bool {
    text.split(&format!("key = \"{key}\", label = "))
        .skip(1)
        .any(|after| {
            after
                .split_once("stats = { items = ")
                .is_none_or(|(_, stats)| !stats.starts_with("0,"))
        })
}

/// A failed request leaves a market with no items. Refuses to write when that would lose prices: when no
/// market has data, or when a market without data has prices in the file at `dest`.
fn keep_existing_prices(datasets: &[NormalizedDataset], dest: &Path) -> Result<()> {
    let existing = match fs::read(dest) {
        Ok(bytes) => Some(String::from_utf8_lossy(&bytes).into_owned()),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => None,
        Err(e) => return Err(e).with_context(|| format!("read {}", dest.display())),
    };
    let none = datasets.iter().all(|d| d.items.is_empty());
    let lost: Vec<String> = datasets
        .iter()
        .filter(|d| d.items.is_empty())
        .filter(|d| {
            none || existing
                .as_deref()
                .is_some_and(|text| has_prices(text, &d.market.market_key()))
        })
        .map(|d| {
            let why: Vec<&str> = d.sources.iter().map(|s| s.status.as_str()).collect();
            format!("{} ({})", d.market.display_label(), why.join("; "))
        })
        .collect();
    if lost.is_empty() {
        return Ok(());
    }
    let kept = match existing {
        Some(_) => format!("The existing prices were kept in {}.", dest.display()),
        None => "No data file was written.".to_string(),
    };
    Err(anyhow!("{kept} The sync got no data for: {}", lost.join(", ")))
}

/// Writes the datasets to `dest`. When Classic Era markets were skipped, a `_classic_era_` destination
/// moves to `_forever_` so Forever prices never land in the Classic Era client.
pub(crate) fn write_datasets(
    now: u64,
    datasets: Vec<NormalizedDataset>,
    dest: &Path,
    skipped_classic: usize,
) -> Result<(usize, PathBuf)> {
    let dest = if skipped_classic > 0 {
        switch_output_flavor(dest, Flavor::Forever)
    } else {
        dest.to_path_buf()
    };
    // The drive can disappear during a sync, and the write would create the folders again.
    find_game_folder(&dest).map_err(|e| anyhow::anyhow!("{e}. The new prices were not written"))?;
    keep_existing_prices(&datasets, &dest)?;
    let multi = MultiMarketDataset {
        generated_at: now,
        markets: datasets,
    };
    let bytes = write_lua_multi_atomic(&multi, &dest)?;
    Ok((bytes, dest))
}

/// Where the saved market profiles go.
fn saved_dest() -> PathBuf {
    resolve_output_path(&load_config().output_path, Flavor::Forever)
}

/// Returns the number of items.
fn run_sync_once(args: &SyncArgs) -> Result<usize> {
    let (markets, skipped_classic) = syncable_markets(resolve_sync_markets(args)?)?;
    if skipped_classic > 0 {
        println!("Skipping {skipped_classic} Classic Era market(s). {NO_CLASSIC_ERA}");
    }
    let dest = match args.output.as_ref() {
        Some(p) => resolve_output_path(p, Flavor::Forever),
        None if args.all_profiles => saved_dest(),
        None => detect_default_output(Flavor::Forever),
    };

    check_addons_folder(&dest)?;
    let now = now_unix();
    let source = begin_sync(now)?;
    let mut datasets = Vec::with_capacity(markets.len());
    for (idx, market) in markets.iter().enumerate() {
        println!(
            "SellThat Companion — syncing [{}/{}] {}",
            idx + 1,
            markets.len(),
            market.display_label()
        );
        let (reports, obs) = fetch(&source, market, now, |msg| println!("  {msg}"));
        let ds = normalize_and_aggregate(now, market.clone(), reports, &obs, args.max_days);
        datasets.push(ds);
    }

    let total_items: usize = datasets.iter().map(|d| d.items.len()).sum();
    let market_count = datasets.len();
    let all_sources: Vec<_> = datasets.iter().flat_map(|d| d.sources.clone()).collect();
    let (bytes, written) = write_datasets(now, datasets, &dest, skipped_classic)?;

    println!(
        "Done: wrote {} market(s), {} total items ({:.1} KB) -> {}",
        market_count,
        total_items,
        bytes as f64 / 1024.0,
        written.display()
    );
    println!("Attribution:");
    let mut seen_credits = std::collections::HashSet::new();
    for s in &all_sources {
        if (s.item_count > 0 || !s.url.is_empty()) && seen_credits.insert(s.credit.clone()) {
            println!("  - {} ({}) — {}", s.credit, s.url, s.status);
        }
    }
    Ok(total_items)
}

fn find_saved_vars(input: Option<PathBuf>) -> Result<PathBuf> {
    if let Some(p) = input {
        return Ok(p);
    }
    let cfg = load_config();
    if let Some(p) = cfg.saved_vars_path.filter(|p| p.is_file()) {
        return Ok(p);
    }
    if let Some(p) = detect_default_saved_vars(&cfg.output_path, cfg.market.flavor) {
        return Ok(p);
    }
    if let Some(p) = detect_default_saved_vars(Path::new("."), Flavor::ClassicEra) {
        return Ok(p);
    }
    Err(anyhow!(
        "could not auto-detect SavedVariables/SellThat.lua; pass --input <path-to-SellThat.lua>"
    ))
}

fn main() -> Result<()> {
    let cli = Cli::parse();
    let is_gui = cli.gui || matches!(cli.command, None | Some(Commands::Gui));
    let _console = console::ConsoleGuard::setup(cli.debug, !is_gui);

    if is_gui {
        if cli.debug {
            eprintln!("[debug] SellThat Companion GUI starting (console will close on exit).");
        }
        let res = gui::run_gui();
        if cli.debug {
            eprintln!("[debug] SellThat Companion GUI closed.");
        }
        return res;
    }

    match cli.command {
        None | Some(Commands::Gui) => unreachable!(),
        Some(Commands::Status { output }) => {
            let cfg = load_config();
            let path = match output {
                Some(p) => resolve_output_path(&p, cfg.market.flavor),
                None if cfg.output_path.is_file() => cfg.output_path,
                None => {
                    let p1 = detect_default_output(cfg.market.flavor);
                    if p1.is_file() {
                        p1
                    } else {
                        detect_default_output(Flavor::ClassicEra)
                    }
                }
            };
            let text = fs::read_to_string(&path)
                .with_context(|| format!("read {}", path.display()))?;
            println!("File: {} ({:.1} KB)", path.display(), text.len() as f64 / 1024.0);
            for line in text.lines().take(35) {
                if line.contains("schema =")
                    || line.contains("generatedAt")
                    || line.contains("market =")
                    || line.contains("stats =")
                    || line.contains("credit =")
                {
                    println!("  {}", line.trim());
                }
            }
            Ok(())
        }
        Some(Commands::Plugins { json, action }) => plugin_cli::run(&action, json),
        Some(Commands::Sync(args)) => run_sync_once(&args).map(|_| ()),
        Some(Commands::Refresh { json, action }) => {
            let all = SyncArgs { all_profiles: true, ..SyncArgs::default() };
            refresh::run(&action, json, now_unix(), || {
                let dest = saved_dest();
                // The job starts in another folder, so a relative path would point to a wrong place.
                anyhow::ensure!(dest.is_absolute(), "Choose the AddOns folder in the window first. No request was sent");
                check_addons_folder(&dest)
            }, || run_sync_once(&all))
        }
        Some(Commands::Watch {
            interval_mins,
            sync,
        }) => {
            let mins = interval_mins.max(15);
            println!(
                "SellThat Companion — background watch started (interval: {} minutes; Ctrl+C to stop).",
                mins
            );
            loop {
                if let Err(e) = run_sync_once(&sync) {
                    eprintln!("Sync failed (will retry in {} minutes): {e:#}", mins);
                }
                println!("Next scheduled sync in {} minutes...", mins);
                std::thread::sleep(Duration::from_secs(mins * 60));
            }
        }
        Some(Commands::Export {
            input,
            out_dir,
            format,
            kind,
        }) => {
            let sv_path = find_saved_vars(input)?;
            let summary = export_finance_files(&sv_path, &out_dir, format, kind)?;
            println!(
                "Exported {} ledger posting(s) and {} daily gold row(s) from {}:",
                summary.ledger_rows,
                summary.gold_rows,
                sv_path.display()
            );
            for f in &summary.files {
                println!("  - {}", f.display());
            }
            Ok(())
        }
        Some(Commands::Radar {
            min_profit,
            min_margin_bp,
            sync,
        }) => {
            let ds = fetch_datasets(&[sync])?.remove(0);
            let today = (now_unix() / 86_400) as u32;
            let alerts = radar::scan_deals(&ds, today, min_profit, min_margin_bp);
            println!("{}", serde_json::to_string_pretty(&alerts)?);
            Ok(())
        }
        Some(Commands::Backtest {
            initial_gold,
            min_profit,
            min_margin_bp,
            max_hold_days,
            sync,
        }) => {
            let ds = fetch_datasets(&[sync])?.remove(0);
            let cfg = backtest::BacktestConfig {
                initial_gold_copper: initial_gold,
                min_profit_copper: min_profit,
                min_margin_bp,
                max_hold_days,
            };
            let report = backtest::run_backtest(&ds, &cfg);
            println!("{}", serde_json::to_string_pretty(&report)?);
            Ok(())
        }
        Some(Commands::Shuffles {
            min_profit,
            min_margin_bp,
            require_velocity,
            sync,
        }) => {
            let ds = fetch_datasets(&[sync])?.remove(0);
            let mut prices = std::collections::HashMap::new();
            let mut velocities = std::collections::HashMap::new();
            for it in &ds.items {
                if let Some(last) = it.days.last() {
                    if last.copper > 0 {
                        prices.insert(it.item_id, last.copper);
                    }
                }
                if let Some(spd) = it.sold_per_day_milli {
                    velocities.insert(it.item_id, spd);
                }
            }
            let cut_bp = match ds.market.faction {
                Faction::Neutral => 1500,
                _ => 500,
            };
            let vel_arg = require_velocity.then_some(&velocities);
            let opps = shuffles::scan_shuffles_gated(
                shuffles::CLASSIC_CONVERSIONS,
                &prices,
                vel_arg,
                None,
                cut_bp,
                min_profit,
                min_margin_bp,
            );
            println!("{}", serde_json::to_string_pretty(&opps)?);
            Ok(())
        }
        Some(Commands::Arbitrage {
            min_profit,
            min_margin_bp,
            stack_listings,
            item_id,
            sync,
        }) => {
            if let Some(raw) = stack_listings {
                let parsed = parse_price_qty_pairs(&raw)?;
                let opp = arbitrage::detect_stack_arbitrage(
                    item_id,
                    &parsed,
                    min_profit,
                    min_margin_bp,
                );
                println!("{}", serde_json::to_string_pretty(&opp)?);
                return Ok(());
            }
            let mut a_sync = sync.clone();
            a_sync.faction = Faction::Alliance;
            let mut h_sync = sync;
            h_sync.faction = Faction::Horde;
            let both = fetch_datasets(&[a_sync, h_sync])?;
            let (ds_a, ds_h) = (&both[0], &both[1]);
            let today = (now_unix() / 86_400) as u32;
            let opps = arbitrage::detect_cross_faction_arbitrage(
                ds_a,
                ds_h,
                today,
                min_profit,
                min_margin_bp,
            );
            println!("{}", serde_json::to_string_pretty(&opps)?);
            Ok(())
        }
        Some(Commands::Seasonality { item_id, sync }) => {
            let ds = fetch_datasets(&[sync])?.remove(0);
            let Some(item) = ds.items.iter().find(|i| i.item_id == item_id) else {
                println!("No history found for item {}.", item_id);
                return Ok(());
            };
            let obs: Vec<(u64, u64)> = item
                .days
                .iter()
                .map(|d| ((d.utc_day as u64) * 86_400, d.copper))
                .collect();
            let cur = item.days.last().map(|d| d.copper).unwrap_or(0);
            match seasonality::analyze_seasonality(&obs, cur) {
                Some(h) => println!(
                    "Item {}: peak weekday={} {:02}:00 UTC, trough weekday={} {:02}:00 UTC, spread={}bp, buy_discount={}bp, weeks={}",
                    item_id, h.peak_weekday, h.peak_hour_utc, h.trough_weekday, h.trough_hour_utc,
                    h.spread_bp, h.buy_discount_bp, h.weeks
                ),
                None => println!("Item {}: no hold-out validated seasonality pattern found.", item_id),
            }
            Ok(())
        }
        Some(Commands::Reset {
            listings,
            target_unit,
            trend_unit,
            wall_price,
            sold_per_day_milli,
            deposit_per_unit,
            neutral,
        }) => {
            let parsed = parse_price_qty_pairs(&listings)?;
            let cut_bp = if neutral { 1500 } else { 500 };
            match reset::evaluate_reset_with_carry(
                &parsed,
                target_unit,
                cut_bp,
                trend_unit,
                wall_price,
                sold_per_day_milli,
                deposit_per_unit,
            ) {
                Some(r) => println!(
                    "Reset target={}c: buy {} units for {}c, break_even={}, gross_profit={}c, dep_cost={}c, net_profit={}c, days_to_clear={:?}, risk={:?}",
                    r.effective_target, r.units_to_buy, r.reset_cost, r.break_even_units,
                    r.projected_profit, r.estimated_deposit_cost, r.net_profit_after_deposits,
                    r.days_to_clear, r.risk
                ),
                None => println!("No reset opportunity below target."),
            }
            Ok(())
        }
    }
}

/// Reads live prices for the analysis commands, one market for each argument. Counts as one sync.
fn fetch_datasets(all: &[SyncArgs]) -> Result<Vec<NormalizedDataset>> {
    let markets = all
        .iter()
        .map(|args| {
            let (markets, _) = syncable_markets(resolve_sync_markets(args)?)?;
            let market = markets.into_iter().next().ok_or_else(|| anyhow!("no market selected"))?;
            Ok((market, args.max_days))
        })
        .collect::<Result<Vec<_>>>()?;
    let now = now_unix();
    let source = begin_sync(now)?;
    markets
        .into_iter()
        .map(|(market, max_days)| {
            let (reports, obs) = fetch(&source, &market, now, |_| {});
            if obs.is_empty() {
                let why: Vec<&str> = reports.iter().map(|r| r.status.as_str()).collect();
                return Err(anyhow!("no prices for {} ({})", market.display_label(), why.join("; ")));
            }
            Ok(normalize_and_aggregate(now, market, reports, &obs, max_days))
        })
        .collect()
}

fn parse_price_qty_pairs(raw: &str) -> Result<Vec<(u64, u64)>> {
    let mut out = Vec::new();
    for part in raw.split(',').map(str::trim).filter(|s| !s.is_empty()) {
        let (p_s, q_s) = part
            .split_once(':')
            .ok_or_else(|| anyhow!("invalid listing '{}': expected price:qty", part))?;
        let p: u64 = p_s.trim().parse().context("invalid listing price")?;
        let q: u64 = q_s.trim().parse().context("invalid listing qty")?;
        out.push((p, q));
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::{AggregatedDay, AggregatedItem, SourceId, SourceReport};

    #[test]
    fn debug_flag_defaults_false_and_works_with_gui_and_cli() {
        let cli = Cli::try_parse_from(["sellthat-companion"]).unwrap();
        assert!(!cli.debug);
        assert!(cli.command.is_none());

        let dbg_gui = Cli::try_parse_from(["sellthat-companion", "--debug"]).unwrap();
        assert!(dbg_gui.debug);
        assert!(dbg_gui.command.is_none());

        let dbg_sync = Cli::try_parse_from(["sellthat-companion", "sync", "--debug"]).unwrap();
        assert!(dbg_sync.debug);
        assert!(matches!(dbg_sync.command, Some(Commands::Sync(_))));
    }

    #[test]
    fn cli_parses_multi_market_export_and_watch_commands() {
        let multi = Cli::try_parse_from([
            "sellthat-companion",
            "sync",
            "--market",
            "forever:us:pve:alliance",
            "--market",
            "classic-era:us:Whitemane:horde",
        ])
        .unwrap();
        match multi.command {
            Some(Commands::Sync(args)) => {
                let parsed = resolve_sync_markets(&args).unwrap();
                assert_eq!(parsed.len(), 2);
                assert_eq!(parsed[0].market_key(), "forever-us-normal-alliance");
                assert_eq!(parsed[1].market_key(), "Whitemane-Horde");
            }
            _ => panic!("expected Sync"),
        }

        let exp = Cli::try_parse_from([
            "sellthat-companion",
            "export",
            "--format",
            "tsv",
            "--kind",
            "ledger",
        ])
        .unwrap();
        assert!(matches!(
            exp.command,
            Some(Commands::Export {
                format: ExportFormat::Tsv,
                kind: ExportKind::Ledger,
                ..
            })
        ));

        let watch = Cli::try_parse_from([
            "sellthat-companion",
            "watch",
            "--interval-mins",
            "60",
            "--all-profiles",
        ])
        .unwrap();
        assert!(matches!(
            watch.command,
            Some(Commands::Watch {
                interval_mins: 60,
                ..
            })
        ));
    }

    fn dataset(faction: Faction, items: usize, status: &str) -> NormalizedDataset {
        let market = MarketSelection { faction, ..MarketSelection::default() };
        let days = vec![AggregatedDay { utc_day: 20796, copper: 1200, sources: vec![SourceId::Plugin], high_spread: false }];
        NormalizedDataset {
            generated_at: 1796785200,
            sources: vec![SourceReport {
                id: SourceId::Plugin,
                code: "u".into(),
                name: "Example".into(),
                credit: "Data by Example".into(),
                url: String::new(),
                fetched_at: 1796785200,
                market_label: market.display_label(),
                item_count: items,
                observation_count: items,
                status: status.into(),
            }],
            items: (0..items)
                .map(|i| AggregatedItem {
                    item_id: 2589 + i as u32,
                    days: days.clone(),
                    sources: vec![SourceId::Plugin],
                    latest_qty: None,
                    sold_per_day_milli: None,
                })
                .collect(),
            market,
            overlap_cells: 0,
            rejected_outliers: 0,
        }
    }

    fn temp_dir(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("sellthat-write-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn files(dir: &Path) -> Vec<String> {
        fs::read_dir(dir).unwrap().map(|e| e.unwrap().file_name().into_string().unwrap()).collect()
    }

    fn write(dest: &Path, datasets: Vec<NormalizedDataset>) -> Result<(usize, PathBuf)> {
        write_datasets(1796785200, datasets, dest, 0)
    }

    #[test]
    fn a_sync_with_no_data_keeps_the_existing_file() {
        let dir = temp_dir("all-empty");
        let dest = dir.join("OutsidePrices.lua");
        write(&dest, vec![dataset(Faction::Alliance, 2, "OK")]).unwrap();
        let good = fs::read(&dest).unwrap();

        let err = write(&dest, vec![dataset(Faction::Alliance, 0, "Error: timed out")]).unwrap_err().to_string();
        assert!(err.contains("existing prices were kept"), "{err}");
        assert!(err.contains("Alliance") && err.contains("Error: timed out"), "{err}");
        assert_eq!(fs::read(&dest).unwrap(), good);
        assert_eq!(files(&dir), ["OutsidePrices.lua"]);
        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn a_game_folder_that_disappears_during_a_sync_is_not_created_again() {
        let dir = temp_dir("drive-lost");
        let addons = dir.join("AddOns");
        let dest = addons.join("SellThat_Data").join("OutsidePrices.lua");
        fs::create_dir_all(addons.join("SellThat")).unwrap();
        fs::write(addons.join("SellThat").join("SellThat_Camelot.toc"), "").unwrap();
        write(&dest, vec![dataset(Faction::Alliance, 2, "OK")]).unwrap();
        assert!(dest.is_file());

        fs::remove_dir_all(&addons).unwrap();
        let err = write(&dest, vec![dataset(Faction::Alliance, 2, "OK")]).unwrap_err().to_string();
        assert!(err.contains("cannot be found") && err.contains("were not written"), "{err}");
        assert!(!addons.exists());
        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn a_first_sync_with_no_data_writes_nothing() {
        let dir = temp_dir("first-empty");
        let dest = dir.join("OutsidePrices.lua");
        assert!(write(&dest, vec![dataset(Faction::Alliance, 0, "Error: timed out")]).is_err());
        assert!(files(&dir).is_empty());
        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn a_market_that_lost_its_data_keeps_the_existing_file() {
        for first in [1, 2] {
            // Both file layouts: one market (schema 1) and several (schema 2).
            let dir = temp_dir(&format!("lost-{first}"));
            let dest = dir.join("OutsidePrices.lua");
            let mut markets = vec![dataset(Faction::Horde, 2, "OK")];
            if first == 2 {
                markets.push(dataset(Faction::Neutral, 1, "OK"));
            }
            write(&dest, markets).unwrap();
            let good = fs::read(&dest).unwrap();

            let err = write(
                &dest,
                vec![dataset(Faction::Alliance, 2, "OK"), dataset(Faction::Horde, 0, "Error: HTTP 500")],
            )
            .unwrap_err()
            .to_string();
            assert!(err.contains("existing prices were kept"), "{err}");
            assert!(err.contains("Horde") && err.contains("HTTP 500") && !err.contains("Alliance"), "{err}");
            assert_eq!(fs::read(&dest).unwrap(), good);
            assert_eq!(files(&dir), ["OutsidePrices.lua"]);
            fs::remove_dir_all(&dir).unwrap();
        }
    }

    #[test]
    fn an_empty_market_that_is_not_in_the_file_does_not_block_the_others() {
        let dir = temp_dir("new-empty");
        let dest = dir.join("OutsidePrices.lua");
        write(&dest, vec![dataset(Faction::Alliance, 1, "OK")]).unwrap();
        let both = || vec![dataset(Faction::Alliance, 2, "OK"), dataset(Faction::Neutral, 0, "OK (0 items)")];
        write(&dest, both()).unwrap();
        let text = fs::read_to_string(&dest).unwrap();
        assert!(text.contains("[2590]"), "the new Alliance prices were written");
        // The empty market is now listed with no items. It still has no prices to lose.
        write(&dest, both()).unwrap();
        assert_eq!(files(&dir), ["OutsidePrices.lua"]);
        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn classic_era_markets_are_skipped_and_never_replace_data() {
        let forever = MarketSelection::default();
        let era = MarketSelection::parse_spec("classic-era:us:Whitemane:horde").unwrap();
        let (kept, skipped) = syncable_markets(vec![era.clone(), forever.clone()]).unwrap();
        assert_eq!((kept, skipped), (vec![forever], 1));
        let err = syncable_markets(vec![era]).unwrap_err();
        assert_eq!(err.to_string(), NO_CLASSIC_ERA);
    }
}

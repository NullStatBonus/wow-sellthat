//! Offline 90-Day Strategy Backtester (ST-024): replays a NormalizedDataset day by day using
//! SellThat's exact conservative integer rules (RobustTrend, 70% BuyRoute, 35% spread cap,
//! 3-day falling-market guard, 20% single-item concentration cap, 5% faction cut).

use crate::model::NormalizedDataset;
use crate::radar::{recent_prior_low_7d, robust_trend_14d, supply_wall_passes};
use serde::Serialize;
use std::collections::HashMap;

const BUY_RATIO_BP: u128 = 7000;
const MAX_SPREAD_BP: u64 = 3500;
const MAX_SHARE_BP: u128 = 2000; // 20% concentration cap per item
const FACTION_CUT_BP: u128 = 500;
const NEUTRAL_CUT_BP: u128 = 1500;
const DEFAULT_DEPOSIT_BP: u128 = 200; // conservative 2% per-day relist deposit proxy when vendor price is absent
const MIN_DEPOSIT_COPPER: u64 = 100;  // 1s minimum AH deposit

fn ceil_cut(sale: u64, cut_bp: u128) -> u64 {
    ((sale as u128) * cut_bp).div_ceil(10000) as u64
}

#[derive(Debug, Clone, Serialize)]
pub struct BacktestConfig {
    pub initial_gold_copper: u64,
    pub min_profit_copper: u64,
    pub min_margin_bp: u64,
    pub max_hold_days: u32,
}

impl Default for BacktestConfig {
    fn default() -> Self {
        Self {
            initial_gold_copper: 10_000_000, // 1,000g
            min_profit_copper: 10_000,       // 1g
            min_margin_bp: 3000,             // 30%
            max_hold_days: 14,
        }
    }
}

#[derive(Debug, Clone, Serialize)]
pub struct BacktestReport {
    pub days_simulated: usize,
    pub initial_gold: u64,
    pub terminal_cash: u64,
    pub terminal_inventory_liquidation: u64,
    pub final_gold: u64,
    pub total_profit: i64,
    pub deposit_burn_total: u64,
    pub roi_bp: i64,
    pub trades_opened: usize,
    pub trades_closed: usize,
    pub wins: usize,
    pub win_rate_bp: Option<u64>,
    pub max_drawdown_bp: u64,
}

struct OpenPos {
    qty: u64,
    buy_unit: u64,
    target_unit: u64,
    entry_day: u32,
    deposit_per_day: u64,
    deposits_paid: u64,
}

pub fn run_backtest(ds: &NormalizedDataset, cfg: &BacktestConfig) -> BacktestReport {
    let mut all_days: Vec<u32> = ds
        .items
        .iter()
        .flat_map(|it| it.days.iter().map(|d| d.utc_day))
        .collect();
    all_days.sort_unstable();
    all_days.dedup();

    if all_days.is_empty() {
        return BacktestReport {
            days_simulated: 0,
            initial_gold: cfg.initial_gold_copper,
            terminal_cash: cfg.initial_gold_copper,
            terminal_inventory_liquidation: 0,
            final_gold: cfg.initial_gold_copper,
            total_profit: 0,
            deposit_burn_total: 0,
            roi_bp: 0,
            trades_opened: 0,
            trades_closed: 0,
            wins: 0,
            win_rate_bp: None,
            max_drawdown_bp: 0,
        };
    }

    // Index price by (item_id, utc_day) for O(1) lookup.
    let mut price_at: HashMap<(u32, u32), u64> = HashMap::new();
    for it in &ds.items {
        for d in &it.days {
            price_at.insert((it.item_id, d.utc_day), d.copper);
        }
    }

    let cut_bp = match ds.market.faction {
        crate::model::Faction::Neutral => NEUTRAL_CUT_BP,
        _ => FACTION_CUT_BP,
    };
    let mut cash: u64 = cfg.initial_gold_copper;
    let mut positions: HashMap<u32, OpenPos> = HashMap::new();
    let mut trades_opened = 0usize;
    let mut trades_closed = 0usize;
    let mut wins = 0usize;
    let mut deposit_burn_total: u64 = 0;
    let mut peak_equity: u64 = cfg.initial_gold_copper;
    let mut max_drawdown_bp: u64 = 0;

    for &day in &all_days {
        // 1. Check exits on open positions; charge daily relist deposit on held days that do not sell.
        let held_ids: Vec<u32> = positions.keys().copied().collect();
        for id in held_ids {
            if let Some(&cur) = price_at.get(&(id, day)) {
                let age = day.saturating_sub(positions[&id].entry_day);
                // Exit when price recovers to >= 90% of target trend, or stop-out at max_hold_days.
                let hit_target = (cur as u128) * 100 >= (positions[&id].target_unit as u128) * 90;
                if hit_target || age >= cfg.max_hold_days {
                    let pos = positions.remove(&id).unwrap();
                    let net_unit = cur.saturating_sub(ceil_cut(cur, cut_bp));
                    let proceeds = net_unit.saturating_mul(pos.qty);
                    let cost = pos.buy_unit.saturating_mul(pos.qty).saturating_add(pos.deposits_paid);
                    cash = cash.saturating_add(proceeds);
                    trades_closed += 1;
                    if proceeds > cost {
                        wins += 1;
                    }
                    continue;
                }
            }
            if let Some(pos) = positions.get_mut(&id) {
                if day > pos.entry_day {
                    let dep = pos.deposit_per_day.min(cash);
                    cash = cash.saturating_sub(dep);
                    pos.deposits_paid = pos.deposits_paid.saturating_add(dep);
                    deposit_burn_total = deposit_burn_total.saturating_add(dep);
                }
            }
        }

        // 2. Scan for new entries on items not already held (honest 1-unit fill at daily min unless velocity/tier known).
        let item_cap = ((cash as u128) * MAX_SHARE_BP / 10000) as u64;
        for it in &ds.items {
            if positions.contains_key(&it.item_id) || item_cap == 0 {
                continue;
            }
            let Some(&cur) = price_at.get(&(it.item_id, day)) else {
                continue;
            };
            if cur == 0 || cur > item_cap {
                continue;
            }
            if it.sold_per_day_milli.is_some_and(|s| s < 100) {
                continue;
            }
            let Some((trend, spread_bp, is_falling)) = robust_trend_14d(it, day) else {
                continue;
            };
            if is_falling || spread_bp > MAX_SPREAD_BP {
                continue;
            }
            if !supply_wall_passes(it.latest_qty, it.sold_per_day_milli) {
                continue;
            }
            if let Some(prior_low) = recent_prior_low_7d(it, day) {
                if cur >= prior_low {
                    continue;
                }
            }
            let max_buy = ((trend as u128) * BUY_RATIO_BP / 10000) as u64;
            if cur > max_buy {
                continue;
            }
            let net_sale = trend.saturating_sub(ceil_cut(trend, cut_bp));
            if net_sale <= cur {
                continue;
            }
            let unit_profit = net_sale - cur;
            // Honest fill cap: 1 unit when velocity/tier is unknown; capped by 1-day liquidity when known.
            let liq_cap = it
                .sold_per_day_milli
                .map(|s| ((s as u64) / 1000).max(1))
                .unwrap_or(1);
            let qty = (item_cap / cur).min(liq_cap).max(1);
            let total_cost = cur.saturating_mul(qty);
            let total_profit = unit_profit.saturating_mul(qty);
            let margin_bp = ((unit_profit as u128) * 10000 / (cur as u128)) as u64;
            let dep_per_day = ((total_cost as u128) * DEFAULT_DEPOSIT_BP / 10000)
                .max(MIN_DEPOSIT_COPPER as u128) as u64;
            if total_cost <= cash
                && total_profit >= cfg.min_profit_copper
                && margin_bp >= cfg.min_margin_bp
            {
                cash -= total_cost;
                positions.insert(
                    it.item_id,
                    OpenPos {
                        qty,
                        buy_unit: cur,
                        target_unit: trend,
                        entry_day: day,
                        deposit_per_day: dep_per_day,
                        deposits_paid: 0,
                    },
                );
                trades_opened += 1;
            }
        }

        // 3. Track equity & drawdown (unsold inventory marked at liquidation value, 0 if unquoted).
        let mut inv_val: u64 = 0;
        for (&id, pos) in &positions {
            if let Some(&q) = price_at.get(&(id, day)) {
                let net_q = q.saturating_sub(ceil_cut(q, cut_bp));
                inv_val = inv_val.saturating_add(net_q.saturating_mul(pos.qty));
            }
        }
        let equity = cash.saturating_add(inv_val);
        if equity > peak_equity {
            peak_equity = equity;
        } else if peak_equity > 0 {
            let dd = (((peak_equity - equity) as u128) * 10000 / (peak_equity as u128)) as u64;
            if dd > max_drawdown_bp {
                max_drawdown_bp = dd;
            }
        }
    }

    // Separate terminal cash from terminal liquidation value (0 when unquoted on last_day; never mark dead stock at cost).
    let last_day = *all_days.last().unwrap();
    let terminal_cash = cash;
    let mut terminal_inventory_liquidation: u64 = 0;
    for (&id, pos) in &positions {
        if let Some(&q) = price_at.get(&(id, last_day)) {
            let net_q = q.saturating_sub(ceil_cut(q, cut_bp)).min(pos.buy_unit);
            terminal_inventory_liquidation =
                terminal_inventory_liquidation.saturating_add(net_q.saturating_mul(pos.qty));
        }
    }
    let final_gold = terminal_cash.saturating_add(terminal_inventory_liquidation);

    let profit_i128 = (final_gold as i128) - (cfg.initial_gold_copper as i128);
    let total_profit = profit_i128.clamp(i64::MIN as i128, i64::MAX as i128) as i64;
    let roi_bp = if cfg.initial_gold_copper > 0 {
        (profit_i128 * 10000 / (cfg.initial_gold_copper as i128))
            .clamp(i64::MIN as i128, i64::MAX as i128) as i64
    } else {
        0
    };
    let win_rate_bp = if trades_closed > 0 {
        Some(((wins as u128) * 10000 / (trades_closed as u128)) as u64)
    } else {
        None
    };

    BacktestReport {
        days_simulated: all_days.len(),
        initial_gold: cfg.initial_gold_copper,
        terminal_cash,
        terminal_inventory_liquidation,
        final_gold,
        total_profit,
        deposit_burn_total,
        roi_bp,
        trades_opened,
        trades_closed,
        wins,
        win_rate_bp,
        max_drawdown_bp,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::{AggregatedDay, AggregatedItem, Faction, Flavor, MarketSelection, Region, Ruleset, SourceId};

    #[test]
    fn backtest_profits_on_mean_reverting_dip() {
        let base = 20000;
        let mut days = Vec::new();
        for i in 0..10 {
            days.push(AggregatedDay {
                utc_day: base + i,
                copper: 10000,
                sources: vec![SourceId::Plugin],
                high_spread: false,
            });
        }
        // Day 10: dip to 6000c (buy!)
        days.push(AggregatedDay {
            utc_day: base + 10,
            copper: 6000,
            sources: vec![SourceId::Plugin],
            high_spread: false,
        });
        // Day 11: recovers to 10000c (sell!)
        days.push(AggregatedDay {
            utc_day: base + 11,
            copper: 10000,
            sources: vec![SourceId::Plugin],
            high_spread: false,
        });

        let ds = NormalizedDataset {
            generated_at: 1000,
            market: MarketSelection {
                flavor: Flavor::Forever,
                region: Region::Us,
                ruleset: Ruleset::Pve,
                realm: None,
                faction: Faction::Alliance,
            },
            sources: vec![],
            items: vec![AggregatedItem {
                item_id: 1,
                days,
                sources: vec![SourceId::Plugin],
                latest_qty: Some(4),
                sold_per_day_milli: Some(5000),
                }],
            overlap_cells: 0,
            rejected_outliers: 0,
        };

        let report = run_backtest(&ds, &BacktestConfig::default());
        assert_eq!(report.trades_opened, 1);
        assert_eq!(report.trades_closed, 1);
        assert_eq!(report.wins, 1);
        assert!(report.total_profit > 0);
        assert_eq!(report.terminal_inventory_liquidation, 0);
        assert_eq!(report.win_rate_bp, Some(10000));
    }

    #[test]
    fn backtest_separates_cash_and_dead_inventory_and_charges_deposits() {
        let base = 20000;
        let mut days = Vec::new();
        for i in 0..10 {
            days.push(AggregatedDay {
                utc_day: base + i,
                copper: 100000,
                sources: vec![SourceId::Plugin],
                high_spread: false,
            });
        }
        // Day 10: dip to 60000c (buy 1 unit), then no recovery on days 11-12, and unquoted on day 13 (another item has day 13).
        days.push(AggregatedDay { utc_day: base + 10, copper: 60000, sources: vec![SourceId::Plugin], high_spread: false });
        days.push(AggregatedDay { utc_day: base + 11, copper: 60000, sources: vec![SourceId::Plugin], high_spread: false });
        days.push(AggregatedDay { utc_day: base + 12, copper: 60000, sources: vec![SourceId::Plugin], high_spread: false });
        let ds = NormalizedDataset {
            generated_at: 1000,
            market: MarketSelection {
                flavor: Flavor::Forever,
                region: Region::Us,
                ruleset: Ruleset::Pve,
                realm: None,
                faction: Faction::Alliance,
            },
            sources: vec![],
            items: vec![
                AggregatedItem {
                    item_id: 1,
                    days,
                    sources: vec![SourceId::Plugin],
                    latest_qty: Some(2),
                    sold_per_day_milli: Some(1000),
                },
                AggregatedItem {
                    item_id: 2,
                    days: vec![AggregatedDay { utc_day: base + 13, copper: 100, sources: vec![SourceId::Plugin], high_spread: false }],
                    sources: vec![SourceId::Plugin],
                    latest_qty: None,
                    sold_per_day_milli: None,
                },
            ],
            overlap_cells: 0,
            rejected_outliers: 0,
        };
        let report = run_backtest(&ds, &BacktestConfig::default());
        assert_eq!(report.trades_opened, 1);
        assert_eq!(report.trades_closed, 0);
        assert!(report.deposit_burn_total > 0, "held days must accrue deposit burn");
        assert_eq!(report.terminal_inventory_liquidation, 0, "unquoted terminal inventory is valued at 0, not cost");
        assert_eq!(report.final_gold, report.terminal_cash);
    }
}

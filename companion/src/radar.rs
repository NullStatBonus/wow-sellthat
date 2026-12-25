//! Live Deal Radar (ST-014): evaluates NormalizedDataset using SellThat's exact conservative
//! integer profit rules (RobustTrend, 70% BuyRoute, 35% spread cap, 3-day falling-market guard)
//! to surface high-confidence deals out-of-game.

use crate::model::{AggregatedItem, NormalizedDataset};
use serde::Serialize;

const BUY_RATIO_BP: u128 = 7000;
const MAX_SPREAD_BP: u64 = 3500;
const FALLING_RATIO_BP: u128 = 8000;
const MIN_DAYS: usize = 5;
const FACTION_CUT_BP: u128 = 500;
const NEUTRAL_CUT_BP: u128 = 1500;

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct DealAlert {
    pub item_id: u32,
    pub buy_unit: u64,
    pub trend_unit: u64,
    pub net_profit_unit: u64,
    pub margin_bp: u64,
    pub spread_bp: u64,
    pub sold_per_day_milli: Option<u32>,
    pub latest_qty: Option<u32>,
}

fn median_floor(sorted: &[u64]) -> u64 {
    let n = sorted.len();
    if n % 2 == 1 {
        sorted[n / 2]
    } else {
        let a = sorted[n / 2 - 1];
        let b = sorted[n / 2];
        a / 2 + b / 2 + ((a % 2) + (b % 2)) / 2
    }
}

fn ceil_cut(sale: u64, cut_bp: u128) -> u64 {
    ((sale as u128) * cut_bp).div_ceil(10000) as u64
}

/// Computes SellThat's exact integer RobustTrend over the last 14 days ending at `today`.
/// Returns `(trend, spread_bp, is_falling)`.
pub fn robust_trend_14d(item: &AggregatedItem, today: u32) -> Option<(u64, u64, bool)> {
    let min_day = today.saturating_sub(13);
    let mut recent: Vec<(u32, u64)> = item
        .days
        .iter()
        .filter(|d| d.utc_day >= min_day && d.utc_day <= today && d.copper > 0)
        .map(|d| (d.utc_day, d.copper))
        .collect();
    if recent.len() < MIN_DAYS {
        return None;
    }
    recent.sort_unstable_by_key(|&(day, _)| day);

    let mut vals: Vec<u64> = recent.iter().map(|&(_, c)| c).collect();
    vals.sort_unstable();
    let m = median_floor(&vals);
    let mut devs: Vec<u64> = vals.iter().map(|&v| v.abs_diff(m)).collect();
    devs.sort_unstable();
    let mad = median_floor(&devs);
    let s: u128 = (14826u128 * (mad as u128)).max(500u128 * (m as u128));

    let mut kept: Vec<u64> = Vec::with_capacity(vals.len());
    for &v in &vals {
        if (v.abs_diff(m) as u128) * 10000 <= 3 * s {
            kept.push(v);
        }
    }
    if kept.len() < MIN_DAYS {
        return None;
    }
    kept.sort_unstable();
    let trend = median_floor(&kept);
    let spread_bp = s.div_ceil(m as u128) as u64;

    // Falling-market guard (matching Rules.RegimeState):
    // 3 newest all < 80% of trend, OR 2-step slide (b <= 95% of a, c < b, c < 80% of trend).
    let fall_cut = ((trend as u128) * FALLING_RATIO_BP / 10000) as u64;
    let is_falling = if recent.len() >= 3 {
        let a = recent[recent.len() - 3].1;
        let b = recent[recent.len() - 2].1;
        let c = recent[recent.len() - 1].1;
        let step_cut = ((a as u128) * 9500 / 10000) as u64;
        (a < fall_cut && b < fall_cut && c < fall_cut) || (b <= step_cut && c < b && c < fall_cut)
    } else {
        false
    };

    Some((trend, spread_bp, is_falling))
}

/// Lowest daily value strictly before `today` in `[today - 6, today - 1]` (matching `Rules.RecentPriorLow`).
pub fn recent_prior_low_7d(item: &AggregatedItem, today: u32) -> Option<u64> {
    let min_day = today.saturating_sub(6);
    item.days
        .iter()
        .filter(|d| d.utc_day >= min_day && d.utc_day < today && d.copper > 0)
        .map(|d| d.copper)
        .min()
}

/// Supply-wall guard matching `Rules.SupplyWall` (5 days of sales with velocity, else < 10 units).
pub fn supply_wall_passes(listed_qty: Option<u32>, sold_per_day_milli: Option<u32>) -> bool {
    let Some(qty) = listed_qty else {
        return true;
    };
    if let Some(spd) = sold_per_day_milli {
        let max_units = ((spd as u64) * 5 / 1000).max(1);
        (qty as u64) <= max_units
    } else {
        qty < 10
    }
}

/// Scans a normalized dataset for today's qualifying deals (matching SellThat's `BuyRoute` + guards).
pub fn scan_deals(ds: &NormalizedDataset, today: u32, min_profit: u64, min_margin_bp: u64) -> Vec<DealAlert> {
    let cut_bp = match ds.market.faction {
        crate::model::Faction::Neutral => NEUTRAL_CUT_BP,
        _ => FACTION_CUT_BP,
    };
    let mut alerts = Vec::new();
    for item in &ds.items {
        let Some(last) = item.days.last() else {
            continue;
        };
        if last.utc_day != today || last.copper == 0 {
            continue;
        }
        let buy_unit = last.copper;
        if let Some(spd) = item.sold_per_day_milli {
            if spd < 100 {
                continue;
            }
        }
        let Some((trend, spread_bp, is_falling)) = robust_trend_14d(item, today) else {
            continue;
        };
        if is_falling || spread_bp > MAX_SPREAD_BP {
            continue;
        }
        if !supply_wall_passes(item.latest_qty, item.sold_per_day_milli) {
            continue;
        }
        if let Some(prior_low) = recent_prior_low_7d(item, today) {
            if buy_unit >= prior_low {
                continue;
            }
        }
        let sell_target = trend;
        let net_sale = sell_target.saturating_sub(ceil_cut(sell_target, cut_bp));
        let max_buy = if item.sold_per_day_milli.is_some_and(|s| s >= 1000) {
            let denom = 10000u128 + (min_margin_bp as u128) + 500u128;
            ((net_sale as u128) * 10000 / denom) as u64
        } else {
            ((sell_target as u128) * BUY_RATIO_BP / 10000) as u64
        };
        if buy_unit > max_buy {
            continue;
        }
        if net_sale <= buy_unit {
            continue;
        }
        let profit = net_sale - buy_unit;
        if profit < min_profit {
            continue;
        }
        let margin_bp = ((profit as u128) * 10000 / (buy_unit as u128)) as u64;
        if margin_bp < min_margin_bp {
            continue;
        }
        alerts.push(DealAlert {
            item_id: item.item_id,
            buy_unit,
            trend_unit: sell_target,
            net_profit_unit: profit,
            margin_bp,
            spread_bp,
            sold_per_day_milli: item.sold_per_day_milli,
            latest_qty: item.latest_qty,
        });
    }
    alerts.sort_unstable_by(|a, b| {
        b.margin_bp
            .cmp(&a.margin_bp)
            .then_with(|| b.net_profit_unit.cmp(&a.net_profit_unit))
            .then_with(|| a.item_id.cmp(&b.item_id))
    });
    alerts
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::{AggregatedDay, Faction, Flavor, MarketSelection, Region, Ruleset, SourceId};

    fn make_ds(items: Vec<AggregatedItem>) -> NormalizedDataset {
        NormalizedDataset {
            generated_at: 1000,
            market: MarketSelection {
                flavor: Flavor::Forever,
                region: Region::Us,
                ruleset: Ruleset::Pve,
                realm: None,
                faction: Faction::Alliance,
            },
            sources: vec![],
            items,
            overlap_cells: 0,
            rejected_outliers: 0,
        }
    }

    fn day(d: u32, c: u64) -> AggregatedDay {
        AggregatedDay {
            utc_day: d,
            copper: c,
            sources: vec![SourceId::Plugin],
            high_spread: false,
        }
    }

    #[test]
    fn finds_valid_dip_and_blocks_falling_market() {
        let today = 20000;
        // Item 1: 10 days at 10000c, today dips to 6000c -> valid flip!
        let mut d1: Vec<AggregatedDay> = (1..=10).rev().map(|i| day(today - i, 10000)).collect();
        d1.push(day(today, 6000));
        // Item 2: 8 days at 10000c, then 3 consecutive depressed days -> falling market!
        let mut d2: Vec<AggregatedDay> = (3..=10).rev().map(|i| day(today - i, 10000)).collect();
        d2.push(day(today - 2, 7500));
        d2.push(day(today - 1, 7000));
        d2.push(day(today, 6000));

        let ds = make_ds(vec![
            AggregatedItem {
                item_id: 1,
                days: d1,
                sources: vec![SourceId::Plugin],
                latest_qty: Some(2),
                sold_per_day_milli: Some(500),
            },
            AggregatedItem {
                item_id: 2,
                days: d2,
                sources: vec![SourceId::Plugin],
                latest_qty: Some(2),
                sold_per_day_milli: Some(500),
            },
        ]);
        let deals = scan_deals(&ds, today, 1000, 3000);
        assert_eq!(deals.len(), 1);
        assert_eq!(deals[0].item_id, 1);
        assert_eq!(deals[0].net_profit_unit, 3500); // 10000 - 500 cut - 6000 buy
    }
}

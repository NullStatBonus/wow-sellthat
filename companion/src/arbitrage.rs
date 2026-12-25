//! Structural Arbitrage Engines:
//! - ST-019: Classic Era stack-size arbitrage (singles/odd stacks vs clean 5/10/20 bundles)
//! - ST-021: Cross-faction Neutral AH arbitrage (Alliance <-> Horde after 15% neutral + 5% dest cuts)

use crate::model::NormalizedDataset;
use serde::Serialize;
use std::collections::HashMap;

const FACTION_CUT_BP: u128 = 500;
const NEUTRAL_CUT_BP: u128 = 1500;

fn ceil_cut(amount: u64, cut_bp: u128) -> u64 {
    ((amount as u128) * cut_bp).div_ceil(10000) as u64
}

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct StackArbOpportunity {
    pub item_id: u32,
    pub buy_stack_size: u64,
    pub sell_stack_size: u64,
    pub buy_unit: u64,
    pub sell_unit: u64,
    pub net_profit_per_unit: u64,
    pub margin_bp: u64,
    pub cheap_units_available: u64,
}

/// Detects stack-size arbitrage on non-commodity AHs (ST-019).
/// `listings` holds `(unit_copper, stack_size)` pairs for one item.
/// Walks actual single-unit price tiers ascending so one cheap single + 19 expensive singles cannot fake a 20-stack arb.
pub fn detect_stack_arbitrage(
    item_id: u32,
    listings: &[(u64, u64)],
    min_profit_per_unit: u64,
    min_margin_bp: u64,
) -> Option<StackArbOpportunity> {
    let mut singles: Vec<u64> = Vec::new();
    let mut min_clean: HashMap<u64, u64> = HashMap::new();
    for &(unit, qty) in listings {
        if unit == 0 || qty == 0 {
            continue;
        }
        if qty == 1 {
            singles.push(unit);
        } else if qty == 5 || qty == 10 || qty == 20 {
            min_clean
                .entry(qty)
                .and_modify(|best| {
                    if unit < *best {
                        *best = unit;
                    }
                })
                .or_insert(unit);
        }
    }
    if singles.is_empty() {
        return None;
    }
    singles.sort_unstable();

    let mut best_opp: Option<StackArbOpportunity> = None;
    for &clean_size in &[5u64, 10, 20] {
        if let Some(&clean_unit) = min_clean.get(&clean_size) {
            let need = clean_size as usize;
            if singles.len() >= need {
                // Exact cost of buying the cheapest `clean_size` singles across real price tiers (ceil per unit).
                let total_buy: u128 = singles[..need].iter().map(|&p| p as u128).sum();
                let avg_buy_unit = total_buy.div_ceil(clean_size as u128) as u64;
                let net_sell = clean_unit.saturating_sub(ceil_cut(clean_unit, FACTION_CUT_BP));
                if net_sell > avg_buy_unit {
                    let profit = net_sell - avg_buy_unit;
                    let margin_bp = ((profit as u128) * 10000 / (avg_buy_unit as u128)) as u64;
                    if profit >= min_profit_per_unit && margin_bp >= min_margin_bp {
                        let cheap_avail = singles.iter().filter(|&&p| p < net_sell).count() as u64;
                        let cand = StackArbOpportunity {
                            item_id,
                            buy_stack_size: 1,
                            sell_stack_size: clean_size,
                            buy_unit: avg_buy_unit,
                            sell_unit: clean_unit,
                            net_profit_per_unit: profit,
                            margin_bp,
                            cheap_units_available: cheap_avail,
                        };
                        if best_opp
                            .as_ref()
                            .map_or(true, |b| cand.net_profit_per_unit > b.net_profit_per_unit)
                        {
                            best_opp = Some(cand);
                        }
                    }
                }
            }
        }
    }
    best_opp
}

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct CrossFactionArb {
    pub item_id: u32,
    pub direction: String,
    pub src_buy_unit: u64,
    pub dest_sell_unit: u64,
    pub neutral_cut_unit: u64,
    pub dest_cut_unit: u64,
    pub net_profit_unit: u64,
    pub margin_bp: u64,
}

/// Evaluates cross-faction Neutral AH arbitrage in both directions between two faction datasets (ST-021).
/// Uses the exact conservative `Rules.NeutralArb` formula: 15% Neutral cut on `src_buy_unit` + 5% dest cut.
pub fn detect_cross_faction_arbitrage(
    alliance: &NormalizedDataset,
    horde: &NormalizedDataset,
    today: u32,
    min_profit: u64,
    min_margin_bp: u64,
) -> Vec<CrossFactionArb> {
    let mut a_prices: HashMap<u32, u64> = HashMap::new();
    for it in &alliance.items {
        if let Some(last) = it.days.last() {
            if last.utc_day == today && last.copper > 0 {
                a_prices.insert(it.item_id, last.copper);
            }
        }
    }
    let mut h_prices: HashMap<u32, u64> = HashMap::new();
    for it in &horde.items {
        if let Some(last) = it.days.last() {
            if last.utc_day == today && last.copper > 0 {
                h_prices.insert(it.item_id, last.copper);
            }
        }
    }

    let mut out = Vec::new();
    for (&id, &a_price) in &a_prices {
        let Some(&h_price) = h_prices.get(&id) else {
            continue;
        };
        for (dir, src, dest) in [
            ("Alliance -> Horde", a_price, h_price),
            ("Horde -> Alliance", h_price, a_price),
        ] {
            let ncut = ceil_cut(src, NEUTRAL_CUT_BP);
            let dcut = ceil_cut(dest, FACTION_CUT_BP);
            let net = dest.saturating_sub(dcut).saturating_sub(ncut);
            if net <= src {
                continue;
            }
            let profit = net - src;
            let basis = src.saturating_add(ncut);
            if basis == 0 {
                continue;
            }
            let margin_bp = ((profit as u128) * 10000 / (basis as u128)) as u64;
            if profit >= min_profit && margin_bp >= min_margin_bp {
                out.push(CrossFactionArb {
                    item_id: id,
                    direction: dir.to_string(),
                    src_buy_unit: src,
                    dest_sell_unit: dest,
                    neutral_cut_unit: ncut,
                    dest_cut_unit: dcut,
                    net_profit_unit: profit,
                    margin_bp,
                });
            }
        }
    }

    out.sort_unstable_by(|a, b| {
        b.margin_bp
            .cmp(&a.margin_bp)
            .then_with(|| b.net_profit_unit.cmp(&a.net_profit_unit))
            .then_with(|| a.item_id.cmp(&b.item_id))
    });
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::{AggregatedDay, AggregatedItem, Faction, Flavor, MarketSelection, Region, Ruleset, SourceId};

    #[test]
    fn detects_singles_to_stack_of_20_repackage() {
        let mut listings = vec![(100, 1); 25];
        listings.push((140, 20));
        let opp = detect_stack_arbitrage(2589, &listings, 20, 2000).unwrap();
        assert_eq!(opp.buy_stack_size, 1);
        assert_eq!(opp.sell_stack_size, 20);
        // net = 140 - ceil(140*5/100=7) = 133; profit = 33c/unit -> 3300 bp
        assert_eq!(opp.net_profit_per_unit, 33);
        assert_eq!(opp.margin_bp, 3300);
    }

    #[test]
    fn detects_cross_faction_neutral_arb() {
        let mk = |faction, copper| NormalizedDataset {
            generated_at: 1000,
            market: MarketSelection {
                flavor: Flavor::Forever,
                region: Region::Us,
                ruleset: Ruleset::Pve,
                realm: None,
                faction,
            },
            sources: vec![],
            items: vec![AggregatedItem {
                item_id: 13468,
                days: vec![AggregatedDay {
                    utc_day: 20000,
                    copper,
                    sources: vec![SourceId::Plugin],
                    high_spread: false,
                }],
                sources: vec![SourceId::Plugin],
                latest_qty: Some(10),
                sold_per_day_milli: None,
            }],
            overlap_cells: 0,
            rejected_outliers: 0,
        };
        let a = mk(Faction::Alliance, 10000);
        let h = mk(Faction::Horde, 20000);
        let arbs = detect_cross_faction_arbitrage(&a, &h, 20000, 1000, 3000);
        assert_eq!(arbs.len(), 1);
        assert_eq!(arbs[0].direction, "Alliance -> Horde");
        assert_eq!(arbs[0].neutral_cut_unit, 1500);
        assert_eq!(arbs[0].dest_cut_unit, 1000);
        assert_eq!(arbs[0].net_profit_unit, 7500);
    }

    #[test]
    fn stack_arb_rejects_one_cheap_single_ahead_of_expensive_singles() {
        // 1 cheap single at 500c + 4 expensive singles at 2000c vs a 5-stack at 1000c each.
        // True average is (500 + 8000)/5 = 1700c > 950c net.
        let listings = vec![(500, 1), (2000, 1), (2000, 1), (2000, 1), (2000, 1), (1000, 5)];
        assert!(detect_stack_arbitrage(2589, &listings, 100, 500).is_none());
    }
}

//! Deterministic Conversion & Shuffle Arbitrage Graph (ST-020).
//! Models zero-RNG Classic / Forever conversions (Cloth -> Bolts, Ore -> Bars, Lesser <-> Greater Essences)
//! and evaluates exact post-5%-cut profit per craft.

use serde::Serialize;
use std::collections::HashMap;

const FACTION_CUT_BP: u128 = 500;

fn ceil_cut(amount: u64, cut_bp: u128) -> u64 {
    ((amount as u128) * cut_bp).div_ceil(10000) as u64
}

#[derive(Debug, Clone, Copy)]
pub struct ConversionRecipe {
    pub name: &'static str,
    pub input_item_id: u32,
    pub input_qty: u64,
    pub output_item_id: u32,
    pub output_qty: u64,
}

/// Core zero-RNG Classic Era / WoW Forever conversion recipes.
pub const CLASSIC_CONVERSIONS: &[ConversionRecipe] = &[
    // Tailoring bolts
    ConversionRecipe { name: "Bolt of Linen Cloth", input_item_id: 2589, input_qty: 2, output_item_id: 2996, output_qty: 1 },
    ConversionRecipe { name: "Bolt of Woolen Cloth", input_item_id: 2592, input_qty: 3, output_item_id: 2997, output_qty: 1 },
    ConversionRecipe { name: "Bolt of Silk Cloth", input_item_id: 4306, input_qty: 4, output_item_id: 4305, output_qty: 1 },
    ConversionRecipe { name: "Bolt of Mageweave", input_item_id: 4338, input_qty: 5, output_item_id: 4339, output_qty: 1 },
    ConversionRecipe { name: "Bolt of Runecloth", input_item_id: 14047, input_qty: 5, output_item_id: 14048, output_qty: 1 },
    // Smelting bars
    ConversionRecipe { name: "Copper Bar", input_item_id: 2770, input_qty: 1, output_item_id: 2840, output_qty: 1 },
    ConversionRecipe { name: "Tin Bar", input_item_id: 2771, input_qty: 1, output_item_id: 3576, output_qty: 1 },
    ConversionRecipe { name: "Iron Bar", input_item_id: 2772, input_qty: 1, output_item_id: 3575, output_qty: 1 },
    ConversionRecipe { name: "Mithril Bar", input_item_id: 3858, input_qty: 1, output_item_id: 3860, output_qty: 1 },
    ConversionRecipe { name: "Thorium Bar", input_item_id: 10620, input_qty: 1, output_item_id: 12359, output_qty: 1 },
    // Enchanting essence splits & combines (zero-skill, zero-cooldown!)
    ConversionRecipe { name: "Greater Magic Essence (combine)", input_item_id: 10938, input_qty: 3, output_item_id: 10939, output_qty: 1 },
    ConversionRecipe { name: "Lesser Magic Essence (split)", input_item_id: 10939, input_qty: 1, output_item_id: 10938, output_qty: 3 },
    ConversionRecipe { name: "Greater Astral Essence (combine)", input_item_id: 10998, input_qty: 3, output_item_id: 11082, output_qty: 1 },
    ConversionRecipe { name: "Lesser Astral Essence (split)", input_item_id: 11082, input_qty: 1, output_item_id: 10998, output_qty: 3 },
    ConversionRecipe { name: "Greater Mystic Essence (combine)", input_item_id: 11134, input_qty: 3, output_item_id: 11135, output_qty: 1 },
    ConversionRecipe { name: "Lesser Mystic Essence (split)", input_item_id: 11135, input_qty: 1, output_item_id: 11134, output_qty: 3 },
    ConversionRecipe { name: "Greater Nether Essence (combine)", input_item_id: 11174, input_qty: 3, output_item_id: 11175, output_qty: 1 },
    ConversionRecipe { name: "Lesser Nether Essence (split)", input_item_id: 11175, input_qty: 1, output_item_id: 11174, output_qty: 3 },
    ConversionRecipe { name: "Greater Eternal Essence (combine)", input_item_id: 16202, input_qty: 3, output_item_id: 16203, output_qty: 1 },
    ConversionRecipe { name: "Lesser Eternal Essence (split)", input_item_id: 16203, input_qty: 1, output_item_id: 16202, output_qty: 3 },
];

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct ShuffleOpportunity {
    pub name: String,
    pub input_item_id: u32,
    pub input_qty: u64,
    pub output_item_id: u32,
    pub output_qty: u64,
    pub input_cost: u64,
    pub output_net: u64,
    pub profit: u64,
    pub margin_bp: u64,
}

/// Evaluates conversion recipes against `prices` (`item_id -> unit copper`) with explicit `cut_bp`,
/// optional output velocity gate (`velocities: item_id -> sold_per_day_milli`, requiring >= 100 milli/day
/// when provided), and optional posting deposit per craft (`deposits: output_item_id -> copper`).
pub fn scan_shuffles_gated(
    recipes: &[ConversionRecipe],
    prices: &HashMap<u32, u64>,
    velocities: Option<&HashMap<u32, u32>>,
    deposits: Option<&HashMap<u32, u64>>,
    cut_bp: u128,
    min_profit: u64,
    min_margin_bp: u64,
) -> Vec<ShuffleOpportunity> {
    let mut out = Vec::new();
    for r in recipes {
        let (Some(&in_unit), Some(&out_unit)) =
            (prices.get(&r.input_item_id), prices.get(&r.output_item_id))
        else {
            continue;
        };
        if in_unit == 0 || out_unit == 0 {
            continue;
        }
        if let Some(vel_map) = velocities {
            match vel_map.get(&r.output_item_id) {
                Some(&spd) if spd >= 100 => {}
                _ => continue,
            }
        }
        let input_cost = in_unit.saturating_mul(r.input_qty);
        let out_net_unit = out_unit.saturating_sub(ceil_cut(out_unit, cut_bp));
        let dep = deposits
            .and_then(|d| d.get(&r.output_item_id).copied())
            .unwrap_or(0)
            .saturating_mul(r.output_qty);
        let output_net = out_net_unit.saturating_mul(r.output_qty).saturating_sub(dep);
        if output_net <= input_cost {
            continue;
        }
        let profit = output_net - input_cost;
        let margin_bp = ((profit as u128) * 10000 / (input_cost as u128)) as u64;
        if profit >= min_profit && margin_bp >= min_margin_bp {
            out.push(ShuffleOpportunity {
                name: r.name.to_string(),
                input_item_id: r.input_item_id,
                input_qty: r.input_qty,
                output_item_id: r.output_item_id,
                output_qty: r.output_qty,
                input_cost,
                output_net,
                profit,
                margin_bp,
            });
        }
    }
    out.sort_unstable_by(|a, b| {
        b.margin_bp
            .cmp(&a.margin_bp)
            .then_with(|| b.profit.cmp(&a.profit))
    });
    out
}

/// Evaluates conversion recipes against `prices` (`item_id -> unit copper`) after the 5% faction AH cut.
pub fn scan_shuffles(
    recipes: &[ConversionRecipe],
    prices: &HashMap<u32, u64>,
    min_profit: u64,
    min_margin_bp: u64,
) -> Vec<ShuffleOpportunity> {
    scan_shuffles_gated(recipes, prices, None, None, FACTION_CUT_BP, min_profit, min_margin_bp)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finds_profitable_essence_split() {
        let mut prices = HashMap::new();
        // Greater Eternal Essence = 30000c, Lesser Eternal Essence = 13000c each (3x -> 39000c gross, 37050c net)
        prices.insert(16203, 30000);
        prices.insert(16202, 13000);
        let shuffles = scan_shuffles(CLASSIC_CONVERSIONS, &prices, 1000, 1000);
        assert_eq!(shuffles.len(), 1);
        assert_eq!(shuffles[0].name, "Lesser Eternal Essence (split)");
        assert_eq!(shuffles[0].profit, 7050);
    }
}

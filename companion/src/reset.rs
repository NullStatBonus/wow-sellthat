//! Market-Reset Feasibility Calculator (ST-022).
//! Uses exact integer copper arithmetic and conservative target capping (`min(target, trend, wall)`).

use crate::orderbook::reset_cost_below;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ResetRisk {
    Low,
    Medium,
    High,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ResetFeasibility {
    /// Conservative post-reset target unit price (capped by trend and/or wall when provided).
    pub effective_target: u64,
    /// Total units listed strictly below `effective_target`.
    pub units_to_buy: u64,
    /// Exact copper cost to buy out all units below `effective_target`.
    pub reset_cost: u64,
    /// Net copper received per unit sold at `effective_target` after AH cut (cut rounded up).
    pub net_unit: u64,
    /// Minimum units that must sell at `effective_target` to recover `reset_cost` (ceiling).
    pub break_even_units: u64,
    /// Projected net profit if every bought unit sells at `effective_target` (can be negative).
    pub projected_profit: i64,
    /// Number of distinct competitor price tiers at or above `effective_target`.
    pub competitor_wall_tiers: usize,
    /// Total competitor units listed at or above `effective_target`.
    pub competitor_wall_units: u64,
    /// Coarse risk bucket based on break-even ratio, competitor wall depth, and carry horizon.
    pub risk: ResetRisk,
    /// Estimated days to clear bought units when market velocity is provided.
    pub days_to_clear: Option<u64>,
    /// Estimated relist deposit cost across the clearing horizon.
    pub estimated_deposit_cost: u64,
    /// Projected net profit after estimated relist deposits.
    pub net_profit_after_deposits: i64,
}

/// Evaluates market-reset feasibility with velocity and deposit carry cost (scenario calculator).
pub fn evaluate_reset_with_carry(
    listings: &[(u64, u64)],
    target_unit: u64,
    cut_bp: u64,
    trend_unit: Option<u64>,
    wall_price: Option<u64>,
    sold_per_day_milli: Option<u32>,
    deposit_per_unit: u64,
) -> Option<ResetFeasibility> {
    if target_unit == 0 || cut_bp >= 10_000 {
        return None;
    }
    let mut effective_target = target_unit;
    if let Some(t) = trend_unit.filter(|&v| v > 0) {
        effective_target = effective_target.min(t);
    }
    if let Some(w) = wall_price.filter(|&v| v > 0) {
        effective_target = effective_target.min(w);
    }

    let est = reset_cost_below(listings, effective_target);
    if est.units_to_buy == 0 || est.total_cost == 0 {
        return None;
    }

    // Round AH cut UP conservatively: cut = ceil(effective_target * cut_bp / 10000).
    let cut = ((effective_target as u128) * (cut_bp as u128)).div_ceil(10_000) as u64;
    let net_unit = effective_target.saturating_sub(cut);
    if net_unit == 0 {
        return None;
    }

    let break_even_units = (est.total_cost as u128).div_ceil(net_unit as u128) as u64;
    let gross_net = (net_unit as u128).saturating_mul(est.units_to_buy as u128);
    let projected_profit = if gross_net >= est.total_cost as u128 {
        (gross_net - est.total_cost as u128).min(i64::MAX as u128) as i64
    } else {
        -((est.total_cost as u128 - gross_net).min(i64::MAX as u128) as i64)
    };

    let mut tiers: Vec<u64> = Vec::new();
    let mut wall_units: u64 = 0;
    for &(p, q) in listings {
        if p >= effective_target && q > 0 {
            wall_units = wall_units.saturating_add(q);
            tiers.push(p);
        }
    }
    tiers.sort_unstable();
    tiers.dedup();
    let competitor_wall_tiers = tiers.len();

    let days_to_clear = sold_per_day_milli
        .filter(|&s| s > 0)
        .map(|s| ((est.units_to_buy as u128) * 1000).div_ceil(s as u128) as u64);
    let relist_days = days_to_clear.unwrap_or(1).max(1);
    let estimated_deposit_cost = deposit_per_unit
        .saturating_mul(est.units_to_buy)
        .saturating_mul(relist_days.saturating_sub(1));
    let net_profit_after_deposits =
        projected_profit.saturating_sub(estimated_deposit_cost.min(i64::MAX as u64) as i64);

    // Risk classification:
    // High if break-even > 80% of units_to_buy, >= 5 competitor tiers, wall_units >= 2x units_to_buy,
    // days_to_clear > 7, or net_profit_after_deposits <= 0.
    let risk = if (break_even_units as u128) * 100 > (est.units_to_buy as u128) * 80
        || competitor_wall_tiers >= 5
        || wall_units >= est.units_to_buy.saturating_mul(2)
        || days_to_clear.is_some_and(|d| d > 7)
        || (deposit_per_unit > 0 && net_profit_after_deposits <= 0)
    {
        ResetRisk::High
    } else if (break_even_units as u128) * 100 > (est.units_to_buy as u128) * 60
        || competitor_wall_tiers >= 2
    {
        ResetRisk::Medium
    } else {
        ResetRisk::Low
    };

    Some(ResetFeasibility {
        effective_target,
        units_to_buy: est.units_to_buy,
        reset_cost: est.total_cost,
        net_unit,
        break_even_units,
        projected_profit,
        competitor_wall_tiers,
        competitor_wall_units: wall_units,
        risk,
        days_to_clear,
        estimated_deposit_cost,
        net_profit_after_deposits,
    })
}

/// Evaluates market-reset feasibility for `(unit_copper, qty)` listings without carry/deposit inputs.
pub fn evaluate_reset(
    listings: &[(u64, u64)],
    target_unit: u64,
    cut_bp: u64,
    trend_unit: Option<u64>,
    wall_price: Option<u64>,
) -> Option<ResetFeasibility> {
    evaluate_reset_with_carry(listings, target_unit, cut_bp, trend_unit, wall_price, None, 0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn computes_exact_reset_cost_and_break_even() {
        // 10 units @ 500c + 10 units @ 700c below target 1000c; 1 wall tier @ 1000c (5 units)
        let listings = vec![(500, 10), (700, 10), (1000, 5)];
        let r = evaluate_reset(&listings, 1000, 500, Some(1200), None).unwrap();
        assert_eq!(r.effective_target, 1000);
        assert_eq!(r.units_to_buy, 20);
        assert_eq!(r.reset_cost, 12_000);
        assert_eq!(r.net_unit, 950);
        assert_eq!(r.break_even_units, 13); // ceil(12000 / 950) = 13
        assert_eq!(r.projected_profit, 7_000); // 20 * 950 - 12000
        assert_eq!(r.competitor_wall_tiers, 1);
        assert_eq!(r.competitor_wall_units, 5);
        assert_eq!(r.risk, ResetRisk::Medium); // 13/20 = 65% > 60%
    }

    #[test]
    fn caps_target_by_trend_and_flags_heavy_competitor_wall() {
        let listings = vec![
            (400, 5),
            (600, 5),
            (800, 10),
            (900, 10),
            (1000, 10),
            (1100, 10),
            (1200, 10),
        ];
        // Target 1200 capped at trend 800 -> buys 10 units for 5000c, faces 5 wall tiers >= 800
        let r = evaluate_reset(&listings, 1200, 500, Some(800), None).unwrap();
        assert_eq!(r.effective_target, 800);
        assert_eq!(r.units_to_buy, 10);
        assert_eq!(r.reset_cost, 5_000);
        assert_eq!(r.competitor_wall_tiers, 5);
        assert_eq!(r.risk, ResetRisk::High);
    }
}

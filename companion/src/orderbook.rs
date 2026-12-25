//! Reset-wall analytics (ST-022): exact cost to clear listings below a target price.

/// Result of computing the exact cost to clear all listings below a target price.
#[allow(dead_code)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ResetEstimate {
    pub units_to_buy: u64,
    pub total_cost: u64,
    pub next_wall_price: Option<u64>,
}

/// Computes exact units and copper needed to buy out all listings strictly below `target_unit`.
#[allow(dead_code)]
pub fn reset_cost_below(listings: &[(u64, u64)], target_unit: u64) -> ResetEstimate {
    let mut rows: Vec<(u64, u64)> = listings
        .iter()
        .copied()
        .filter(|&(p, q)| p > 0 && q > 0)
        .collect();
    rows.sort_unstable_by_key(|&(p, _)| p);

    let mut units = 0u64;
    let mut cost = 0u128;
    let mut next_wall = None;
    for (p, q) in rows {
        if p < target_unit {
            units = units.saturating_add(q);
            cost = cost.saturating_add((p as u128) * (q as u128));
        } else {
            next_wall = Some(p);
            break;
        }
    }
    ResetEstimate {
        units_to_buy: units,
        total_cost: cost.min(u64::MAX as u128) as u64,
        next_wall_price: next_wall,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reset_cost_sums_listings_below_target() {
        let listings = vec![(800, 5), (900, 10), (1000, 50), (1200, 20)];
        let r = reset_cost_below(&listings, 1000);
        assert_eq!(r.units_to_buy, 15);
        assert_eq!(r.total_cost, 5 * 800 + 10 * 900);
        assert_eq!(r.next_wall_price, Some(1000));
    }
}

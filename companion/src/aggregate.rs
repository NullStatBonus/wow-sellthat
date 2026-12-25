use crate::model::{
    unix_to_utc_day, AggregatedDay, AggregatedItem, MarketSelection, NormalizedDataset,
    RawObservation, SourceId, SourceReport, MAX_LUA_COPPER,
};
use std::collections::BTreeMap;

/// Maximum history days retained per item (matches SellThat's 90-day retention guardrail G1.10).
pub const MAX_HISTORY_DAYS: usize = 90;

/// Conservative lower-median of a non-empty sorted slice of integer copper values.
/// For even lengths, picks the lower middle element so projections never round upward.
fn lower_median_sorted(sorted: &[u64]) -> u64 {
    debug_assert!(!sorted.is_empty());
    sorted[(sorted.len() - 1) / 2]
}

/// Aggregates overlapping source prices for one (item_id, utc_day) using conservative financial rules:
/// - 1 source: use its copper price directly.
/// - 2 sources: take the conservative lower price (never average upward into a spiked scan) and flag
///   `high_spread` when spread exceeds 35% (SellThat's volatility bound).
/// - 3+ sources: reject outliers beyond 3.5 * MAD from the lower-median (matching `Rules.RobustTrend`),
///   then take the lower-median of the surviving values.
///
/// Returns `(copper, high_spread, rejected_count)`.
pub fn aggregate_cell(prices: &[u64]) -> Option<(u64, bool, usize)> {
    // Fast stack path for <= 8 sources (all production cells have <= 5 sources).
    let mut stack_vals = [0u64; 8];
    let mut heap_vals = Vec::new();
    let vals: &mut [u64] = if prices.len() <= stack_vals.len() {
        let mut n = 0usize;
        for &p in prices {
            if p > 0 && p <= MAX_LUA_COPPER {
                stack_vals[n] = p;
                n += 1;
            }
        }
        &mut stack_vals[..n]
    } else {
        heap_vals.extend(prices.iter().copied().filter(|&p| p > 0 && p <= MAX_LUA_COPPER));
        &mut heap_vals[..]
    };
    if vals.is_empty() {
        return None;
    }
    vals.sort_unstable();

    match vals.len() {
        1 => Some((vals[0], false, 0)),
        2 => {
            let (lo, hi) = (vals[0], vals[1]);
            // Spread > 35% -> (hi - lo) * 100 > lo * 35 (using u128 to prevent overflow)
            let high_spread = ((hi - lo) as u128) * 100 > (lo as u128) * 35;
            Some((lo, high_spread, 0))
        }
        len => {
            let med = lower_median_sorted(vals);
            let mut stack_devs = [0u64; 8];
            let mut heap_devs = Vec::new();
            let devs: &mut [u64] = if len <= stack_devs.len() {
                for (i, &v) in vals.iter().enumerate() {
                    stack_devs[i] = v.abs_diff(med);
                }
                &mut stack_devs[..len]
            } else {
                heap_devs.extend(vals.iter().map(|&v| v.abs_diff(med)));
                &mut heap_devs[..]
            };
            devs.sort_unstable();
            let mad = lower_median_sorted(devs);

            let mut stack_kept = [0u64; 8];
            let mut heap_kept = Vec::new();
            let mut k_len = 0usize;
            let mut rejected = 0usize;
            for &v in vals.iter() {
                let keep = if mad == 0 {
                    (v.abs_diff(med) as u128) * 100 <= (med as u128) * 35
                } else {
                    (v.abs_diff(med) as u128) * 2 <= (mad as u128) * 7
                };
                if keep {
                    if len <= stack_kept.len() {
                        stack_kept[k_len] = v;
                    } else {
                        heap_kept.push(v);
                    }
                    k_len += 1;
                } else {
                    rejected += 1;
                }
            }

            let (kept, final_rej): (&[u64], usize) = if k_len == 0 {
                (vals, 0)
            } else if len <= stack_kept.len() {
                (&stack_kept[..k_len], rejected)
            } else {
                (&heap_kept[..], rejected)
            };

            let lo = kept[0];
            let hi = *kept.last().unwrap();
            let high_spread = ((hi - lo) as u128) * 100 > (lo as u128) * 35;
            Some((lower_median_sorted(kept), high_spread, final_rej))
        }
    }
}

#[derive(Default, Clone, Copy)]
struct DayAcc {
    by_source: [u64; 2],
    min_qty: Option<u32>,
}

/// Normalizes and aggregates all raw observations across sources into a single consistent dataset.
pub fn normalize_and_aggregate(
    generated_at: u64,
    market: MarketSelection,
    sources: Vec<SourceReport>,
    observations: &[RawObservation],
    max_days: usize,
) -> NormalizedDataset {
    let limit = max_days.max(1);
    let ref_day = unix_to_utc_day(generated_at);
    // Reject corrupted epoch-zero or far-future timestamps so calendar-day gaps stay bounded.
    let (min_valid_day, max_valid_day) = if ref_day > 0 {
        (
            ref_day.saturating_sub((limit as u32).saturating_add(2)).max(1),
            ref_day.saturating_add(1),
        )
    } else {
        (1, u32::MAX)
    };

    let mut by_item: BTreeMap<u32, BTreeMap<u32, DayAcc>> = BTreeMap::new();
    let mut spd_by_item: BTreeMap<u32, Vec<u32>> = BTreeMap::new();

    for obs in observations {
        if obs.item_id == 0
            || obs.copper == 0
            || obs.copper > MAX_LUA_COPPER
            || obs.utc_day < min_valid_day
            || obs.utc_day > max_valid_day
        {
            continue;
        }
        let day_map = by_item.entry(obs.item_id).or_default();
        let acc = day_map.entry(obs.utc_day).or_default();
        let s_idx = obs.source.index();
        if acc.by_source[s_idx] == 0 || obs.copper < acc.by_source[s_idx] {
            acc.by_source[s_idx] = obs.copper;
        }
        if let Some(q) = obs.qty.filter(|&x| x > 0) {
            acc.min_qty = Some(acc.min_qty.map_or(q, |cur| cur.min(q)));
        }
        if let Some(spd) = obs.sold_per_day_milli {
            spd_by_item.entry(obs.item_id).or_default().push(spd);
        }
    }

    let mut items = Vec::with_capacity(by_item.len());
    let mut overlap_cells = 0usize;
    let mut rejected_outliers = 0usize;

    for (item_id, day_map) in by_item {
        let mut days: Vec<AggregatedDay> = Vec::with_capacity(day_map.len().min(limit));
        let mut item_source_mask = [false; 2];
        let mut day_aux: Vec<Option<u32>> = Vec::with_capacity(day_map.len());

        for (utc_day, acc) in day_map {
            let mut prices = [0u64; 2];
            let mut srcs = Vec::new();
            let mut n = 0usize;
            for (idx, &p) in acc.by_source.iter().enumerate() {
                if p > 0 {
                    prices[n] = p;
                    n += 1;
                    if let Some(sid) = SourceId::from_index(idx) {
                        srcs.push(sid);
                    }
                }
            }
            if n > 1 {
                overlap_cells += 1;
            }
            if let Some((copper, high_spread, rej)) = aggregate_cell(&prices[..n]) {
                rejected_outliers += rej;
                for s in &srcs {
                    item_source_mask[s.index()] = true;
                }
                days.push(AggregatedDay {
                    utc_day,
                    copper,
                    sources: srcs,
                    high_spread,
                });
                day_aux.push(acc.min_qty);
            }
        }

        if days.is_empty() {
            continue;
        }

        // Keep only the newest `limit` days (already sorted oldest -> newest by BTreeMap).
        if days.len() > limit {
            let start = days.len() - limit;
            days = days.split_off(start);
        }

        let latest_qty = *day_aux.last().unwrap();

        let sold_per_day_milli = spd_by_item.get_mut(&item_id).and_then(|v| {
            if v.is_empty() {
                return None;
            }
            v.sort_unstable();
            Some(v[(v.len() - 1) / 2])
        });

        let mut item_sources = Vec::new();
        for (idx, &present) in item_source_mask.iter().enumerate() {
            if present {
                if let Some(sid) = SourceId::from_index(idx) {
                    item_sources.push(sid);
                }
            }
        }

        items.push(AggregatedItem {
            item_id,
            days,
            sources: item_sources,
            latest_qty,
            sold_per_day_milli,
        });
    }

    NormalizedDataset {
        generated_at,
        market,
        sources,
        items,
        overlap_cells,
        rejected_outliers,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::{conservative_copper, unix_to_utc_day};

    #[test]
    fn unit_conversions_round_down_conservatively() {
        assert_eq!(unix_to_utc_day(1796785200), 20796);
        assert_eq!(conservative_copper(Some(500), Some(650), Some(700)), Some(500));
        assert_eq!(conservative_copper(Some(800), Some(650), Some(700)), Some(650));
        assert_eq!(conservative_copper(Some(0), None, Some(400)), Some(400));
        assert_eq!(conservative_copper(Some(0), Some(0), None), None);
    }

    #[test]
    fn single_source_passes_through() {
        assert_eq!(aggregate_cell(&[1000]), Some((1000, false, 0)));
    }

    #[test]
    fn two_sources_take_conservative_lower_and_flag_spread() {
        // Within 35%: 1000 vs 1200 (20% spread) -> conservative 1000, not high_spread
        assert_eq!(aggregate_cell(&[1200, 1000]), Some((1000, false, 0)));
        // Above 35%: 1000 vs 2500 (150% spread) -> conservative 1000, high_spread = true
        assert_eq!(aggregate_cell(&[1000, 2500]), Some((1000, true, 0)));
    }

    #[test]
    fn three_plus_sources_reject_mad_outliers_and_take_lower_median() {
        // 1000, 1020, 1050, 99999 -> 99999 rejected as outlier; lower-median of [1000, 1020, 1050] = 1020
        assert_eq!(
            aggregate_cell(&[1000, 1020, 1050, 99_999]),
            Some((1020, false, 1))
        );
        // Tight consensus with one spike: 1000, 1000, 1000, 50000 -> 50000 dropped
        assert_eq!(
            aggregate_cell(&[1000, 1000, 1000, 50_000]),
            Some((1000, false, 1))
        );
    }

    #[test]
    fn overlap_aggregation_preserves_attribution_and_caps_days() {
        let obs = vec![
            RawObservation {
                source: SourceId::Plugin,
                item_id: 2589,
                utc_day: 20795,
                copper: 500,
                qty: Some(40),
                sold_per_day_milli: Some(250),
            },
            RawObservation {
                source: SourceId::LocalSnapshot,
                item_id: 2589,
                utc_day: 20795,
                copper: 600,
                qty: Some(25),
                sold_per_day_milli: None,
            },
            RawObservation {
                source: SourceId::Plugin,
                item_id: 2589,
                utc_day: 20796,
                copper: 520,
                qty: Some(30),
                sold_per_day_milli: Some(260),
            },
        ];
        let ds = normalize_and_aggregate(1796785200, MarketSelection::default(), vec![], &obs, 90);
        assert_eq!(ds.items.len(), 1);
        assert_eq!(ds.overlap_cells, 1);
        let it = &ds.items[0];
        assert_eq!(it.item_id, 2589);
        assert_eq!(it.days.len(), 2);
        assert_eq!(it.days[0].copper, 500);
        assert_eq!(it.days[1].copper, 520);
        assert_eq!(it.sources, vec![SourceId::Plugin, SourceId::LocalSnapshot]);
        assert_eq!(it.latest_qty, Some(30));
        assert_eq!(it.sold_per_day_milli, Some(250));
    }

    #[test]
    fn rejects_epoch_gap_dos_ms_timestamps_and_above_2_pow_53_copper() {
        // Millisecond timestamps normalize cleanly instead of creating 20,000,000-day gaps.
        assert_eq!(unix_to_utc_day(1_796_785_200_000), 20_796);
        assert_eq!(conservative_copper(Some(1u64 << 54), None, None), None);

        let obs = vec![
            // Corrupted epoch-day 1 observation that would otherwise create a 20,795-comma gap
            RawObservation {
                source: SourceId::Plugin,
                item_id: 2589,
                utc_day: 1,
                copper: 500,
                qty: None,
                sold_per_day_milli: None,
            },
            // Corrupted > 2^53 copper observation
            RawObservation {
                source: SourceId::Plugin,
                item_id: 2589,
                utc_day: 20796,
                copper: 1u64 << 54,
                qty: None,
                sold_per_day_milli: None,
            },
            // Valid today observation
            RawObservation {
                source: SourceId::Plugin,
                item_id: 2589,
                utc_day: 20796,
                copper: 520,
                qty: Some(12),
                sold_per_day_milli: None,
            },
        ];
        let ds = normalize_and_aggregate(1_796_785_200, MarketSelection::default(), vec![], &obs, 90);
        assert_eq!(ds.items.len(), 1);
        assert_eq!(ds.items[0].days.len(), 1);
        assert_eq!(ds.items[0].days[0].utc_day, 20796);
        assert_eq!(ds.items[0].days[0].copper, 520);
    }
}

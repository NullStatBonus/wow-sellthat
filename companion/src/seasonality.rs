//! Intraday & Raid-Reset Seasonality Curves (ST-017).
//! Computes informational timing hints from >= 4 weeks of hourly snapshots when peak-to-trough
//! spread is >= 15% (1500 bp). Never inflates base projections.

use std::collections::BTreeMap;

/// Minimum history span required before emitting a seasonality hint (28 days = 4 weeks).
pub const MIN_SPAN_SECS: u64 = 28 * 86_400;
/// Minimum peak-to-trough spread in basis points (1500 bp = 15%).
pub const MIN_SPREAD_BP: u64 = 1500;
/// Minimum distinct observations in both peak and trough buckets.
pub const MIN_BUCKET_OBS: usize = 3;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SeasonalityHint {
    /// Peak weekday (0 = Sun, 1 = Mon, ..., 6 = Sat) in UTC.
    pub peak_weekday: u8,
    /// Peak hour (0..23) in UTC.
    pub peak_hour_utc: u8,
    /// Trough weekday (0 = Sun, ..., 6 = Sat) in UTC.
    pub trough_weekday: u8,
    /// Trough hour (0..23) in UTC.
    pub trough_hour_utc: u8,
    /// Peak-to-trough spread in basis points: floor((peak - trough) * 10000 / trough).
    pub spread_bp: u64,
    /// Current discount below peak in basis points (0 when at or above peak).
    pub buy_discount_bp: u64,
    /// Number of full weeks covered by the sample.
    pub weeks: u8,
}

/// Converts a Unix timestamp (seconds) to `(weekday_sun0, hour_utc)`.
/// 1970-01-01 was Thursday (weekday = 4).
pub fn unix_to_weekday_hour(ts: u64) -> (u8, u8) {
    let day = ts / 86_400;
    let weekday = ((day + 4) % 7) as u8;
    let hour = ((ts % 86_400) / 3600) as u8;
    (weekday, hour)
}

fn lower_median(vals: &mut [u64]) -> u64 {
    vals.sort_unstable();
    vals[(vals.len() - 1) / 2]
}

/// Analyzes `(unix_ts, copper)` observations and returns an informational `SeasonalityHint`
/// when >= 4 weeks of history show a consistent >= 15% intraday/weekly spread.
pub fn analyze_seasonality(
    observations: &[(u64, u64)],
    current_copper: u64,
) -> Option<SeasonalityHint> {
    let valid: Vec<(u64, u64)> = observations
        .iter()
        .copied()
        .filter(|&(ts, p)| ts > 0 && p > 0)
        .collect();
    if valid.len() < MIN_BUCKET_OBS * 2 {
        return None;
    }

    let min_ts = valid.iter().map(|&(t, _)| t).min()?;
    let max_ts = valid.iter().map(|&(t, _)| t).max()?;
    if max_ts.saturating_sub(min_ts) < MIN_SPAN_SECS {
        return None;
    }

    // Group by (weekday, 4-hour block start) and track distinct week numbers so 3 observations from the same
    // week cannot qualify a bucket. Reserve the final 7 days as a hold-out check when observations exist there.
    let holdout_start = max_ts.saturating_sub(7 * 86_400);
    let mut train_buckets: BTreeMap<(u8, u8), Vec<(u64, u64)>> = BTreeMap::new();
    let mut holdout_buckets: BTreeMap<(u8, u8), Vec<u64>> = BTreeMap::new();
    for &(ts, price) in &valid {
        let (wd, hr) = unix_to_weekday_hour(ts);
        let block = (hr / 4) * 4;
        let week_id = ts / (7 * 86_400);
        if ts > holdout_start {
            holdout_buckets.entry((wd, block)).or_default().push(price);
        } else {
            train_buckets
                .entry((wd, block))
                .or_default()
                .push((week_id, price));
        }
    }

    let mut best_peak: Option<((u8, u8), u64)> = None;
    let mut best_trough: Option<((u8, u8), u64)> = None;
    for (key, pairs) in train_buckets {
        let mut distinct_weeks: Vec<u64> = pairs.iter().map(|&(w, _)| w).collect();
        distinct_weeks.sort_unstable();
        distinct_weeks.dedup();
        if distinct_weeks.len() < MIN_BUCKET_OBS {
            continue;
        }
        let mut vals: Vec<u64> = pairs.iter().map(|&(_, p)| p).collect();
        let med = lower_median(&mut vals);
        if best_peak.map_or(true, |(_, p)| med > p) {
            best_peak = Some((key, med));
        }
        if best_trough.map_or(true, |(_, t)| med < t) {
            best_trough = Some((key, med));
        }
    }

    let ((peak_wd, peak_hr), peak_price) = best_peak?;
    let ((trough_wd, trough_hr), trough_price) = best_trough?;
    if trough_price == 0 || peak_price <= trough_price {
        return None;
    }

    // Hold-out verification: if both peak and trough buckets were observed in the final hold-out week,
    // require the direction (peak > trough) to persist out-of-sample.
    if let (Some(hp), Some(ht)) = (
        holdout_buckets.get(&(peak_wd, peak_hr)).cloned(),
        holdout_buckets.get(&(trough_wd, trough_hr)).cloned(),
    ) {
        let mut hp = hp;
        let mut ht = ht;
        if lower_median(&mut hp) <= lower_median(&mut ht) {
            return None;
        }
    }

    let spread_bp = (((peak_price - trough_price) as u128) * 10_000 / (trough_price as u128)) as u64;
    if spread_bp < MIN_SPREAD_BP {
        return None;
    }

    let buy_discount_bp = if current_copper > 0 && current_copper < peak_price {
        (((peak_price - current_copper) as u128) * 10_000 / (peak_price as u128)) as u64
    } else {
        0
    };
    let weeks = ((max_ts - min_ts) / (7 * 86_400)).min(255) as u8;

    Some(SeasonalityHint {
        peak_weekday: peak_wd,
        peak_hour_utc: peak_hr,
        trough_weekday: trough_wd,
        trough_hour_utc: trough_hr,
        spread_bp,
        buy_discount_bp,
        weeks,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_raid_night_peak_over_five_weeks() {
        // 5 weeks: Sunday 08:00 UTC farm trough at 8000c vs Tuesday 20:00 UTC raid peak at 10500c (+31.25%)
        // 2026-01-04 00:00 UTC is a Sunday (day 20457; (20457+4)%7 == 0)
        let base_sun = 20_457_u64 * 86_400;
        let mut obs = Vec::new();
        for w in 0..5_u64 {
            let sun_08 = base_sun + w * 7 * 86_400 + 8 * 3600;
            let tue_20 = base_sun + (w * 7 + 2) * 86_400 + 20 * 3600;
            obs.push((sun_08, 8000));
            obs.push((tue_20, 10500));
        }
        let hint = analyze_seasonality(&obs, 8400).unwrap();
        assert_eq!(hint.trough_weekday, 0);
        assert_eq!(hint.trough_hour_utc, 8);
        assert_eq!(hint.peak_weekday, 2);
        assert_eq!(hint.peak_hour_utc, 20);
        assert_eq!(hint.spread_bp, 3125);
        assert_eq!(hint.buy_discount_bp, 2000); // (10500 - 8400) / 10500 = 20%
        assert!(hint.weeks >= 4);
    }

    #[test]
    fn ignores_flat_prices_and_short_history() {
        let base = 20_457_u64 * 86_400;
        let mut flat = Vec::new();
        for w in 0..5_u64 {
            flat.push((base + w * 7 * 86_400 + 8 * 3600, 1000));
            flat.push((base + (w * 7 + 2) * 86_400 + 20 * 3600, 1050)); // only +5%
        }
        assert!(analyze_seasonality(&flat, 1000).is_none());

        let short = vec![(base, 8000), (base + 2 * 86_400, 12000)];
        assert!(analyze_seasonality(&short, 8000).is_none());
    }
}

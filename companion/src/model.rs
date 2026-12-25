use serde::{Deserialize, Serialize};
use std::fmt;

/// Game client flavor.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, clap::ValueEnum)]
#[serde(rename_all = "kebab-case")]
pub enum Flavor {
    Forever,
    ClassicEra,
}

impl Flavor {
    pub fn as_str(&self) -> &'static str {
        match self {
            Flavor::Forever => "forever",
            Flavor::ClassicEra => "classic-era",
        }
    }

    pub fn label(&self) -> &'static str {
        match self {
            Flavor::Forever => "WoW Forever",
            Flavor::ClassicEra => "Classic Era",
        }
    }
}

impl fmt::Display for Flavor {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.label())
    }
}

/// Geographic region.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, clap::ValueEnum)]
#[serde(rename_all = "lowercase")]
pub enum Region {
    Us,
    Eu,
}

impl Region {
    pub fn as_str(&self) -> &'static str {
        match self {
            Region::Us => "us",
            Region::Eu => "eu",
        }
    }

    pub fn label(&self) -> &'static str {
        match self {
            Region::Us => "US",
            Region::Eu => "EU",
        }
    }
}

impl fmt::Display for Region {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.label())
    }
}

/// Server ruleset / playstyle for WoW Forever.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, clap::ValueEnum)]
#[serde(rename_all = "lowercase")]
pub enum Ruleset {
    Pve,
    Pvp,
    Rp,
    Rppvp,
}

impl Ruleset {
    pub fn key(&self) -> &'static str {
        match self {
            Ruleset::Pve => "normal",
            Ruleset::Pvp => "pvp",
            Ruleset::Rp => "rp",
            Ruleset::Rppvp => "rppvp",
        }
    }

    pub fn label(&self) -> &'static str {
        match self {
            Ruleset::Pve => "PvE",
            Ruleset::Pvp => "PvP",
            Ruleset::Rp => "Roleplay",
            Ruleset::Rppvp => "Roleplay PvP",
        }
    }
}

impl fmt::Display for Ruleset {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.label())
    }
}

/// Auction house faction.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, clap::ValueEnum)]
#[serde(rename_all = "lowercase")]
pub enum Faction {
    Alliance,
    Horde,
    Neutral,
}

impl Faction {
    pub fn as_str(&self) -> &'static str {
        match self {
            Faction::Alliance => "alliance",
            Faction::Horde => "horde",
            Faction::Neutral => "neutral",
        }
    }

    pub fn label(&self) -> &'static str {
        match self {
            Faction::Alliance => "Alliance",
            Faction::Horde => "Horde",
            Faction::Neutral => "Neutral (Blackwater)",
        }
    }
}

impl fmt::Display for Faction {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.label())
    }
}

/// Short, stable source identifier used for per-item attribution tags in Lua.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum SourceId {
    /// The data source plugin. One is in use at a time.
    Plugin,
    LocalSnapshot,
}

impl SourceId {
    pub fn code(&self) -> &'static str {
        match self {
            SourceId::Plugin => "u",
            SourceId::LocalSnapshot => "l",
        }
    }

    pub fn index(&self) -> usize {
        match self {
            SourceId::Plugin => 0,
            SourceId::LocalSnapshot => 1,
        }
    }

    pub fn from_index(idx: usize) -> Option<Self> {
        match idx {
            0 => Some(SourceId::Plugin),
            1 => Some(SourceId::LocalSnapshot),
            _ => None,
        }
    }

}

/// User-selected market target. Defaults to WoW Forever, US, PvE, Alliance.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MarketSelection {
    pub flavor: Flavor,
    pub region: Region,
    pub ruleset: Ruleset,
    pub realm: Option<String>,
    pub faction: Faction,
}

impl Default for MarketSelection {
    fn default() -> Self {
        Self {
            flavor: Flavor::Forever,
            region: Region::Us,
            ruleset: Ruleset::Pve,
            realm: None,
            faction: Faction::Alliance,
        }
    }
}

impl MarketSelection {
    /// Human-readable market key matching SellThat's market naming.
    pub fn market_key(&self) -> String {
        match self.flavor {
            Flavor::Forever => format!(
                "forever-{}-{}-{}",
                self.region.as_str(),
                self.ruleset.key(),
                self.faction.as_str()
            ),
            Flavor::ClassicEra => {
                let realm = self
                    .realm
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .unwrap_or("default");
                format!("{}-{}", realm, self.faction.label())
            }
        }
    }

    pub fn display_label(&self) -> String {
        match self.flavor {
            Flavor::Forever => format!(
                "{} · {} · {} · {}",
                self.flavor.label(),
                self.region.label(),
                self.ruleset.label(),
                self.faction.label()
            ),
            Flavor::ClassicEra => format!(
                "{} · {} · {} · {}",
                self.flavor.label(),
                self.region.label(),
                self.realm.as_deref().unwrap_or("Select Realm"),
                self.faction.label()
            ),
        }
    }

    /// Parses a compact CLI market spec:
    /// - Forever: `forever:us:pve:alliance` (`flavor:region:ruleset:faction`)
    /// - Classic Era: `classic-era:us:Whitemane:alliance` (`flavor:region:realm:faction`)
    pub fn parse_spec(spec: &str) -> anyhow::Result<Self> {
        let parts: Vec<&str> = spec.split(':').map(str::trim).collect();
        if parts.len() != 4 {
            anyhow::bail!(
                "invalid market spec '{}': expected 4 colon-separated fields (e.g. forever:us:pve:alliance or classic-era:us:Whitemane:alliance)",
                spec
            );
        }
        let flavor = match parts[0].to_ascii_lowercase().as_str() {
            "forever" => Flavor::Forever,
            "classic-era" | "classic_era" | "classic" => Flavor::ClassicEra,
            other => anyhow::bail!("unknown flavor '{}' in market spec '{}'", other, spec),
        };
        let region = match parts[1].to_ascii_lowercase().as_str() {
            "us" | "na" => Region::Us,
            "eu" => Region::Eu,
            other => anyhow::bail!("unknown region '{}' in market spec '{}'", other, spec),
        };
        let faction = match parts[3].to_ascii_lowercase().as_str() {
            "alliance" | "a" => Faction::Alliance,
            "horde" | "h" => Faction::Horde,
            "neutral" | "n" => Faction::Neutral,
            other => anyhow::bail!("unknown faction '{}' in market spec '{}'", other, spec),
        };
        match flavor {
            Flavor::Forever => {
                let ruleset = match parts[2].to_ascii_lowercase().as_str() {
                    "pve" | "normal" => Ruleset::Pve,
                    "pvp" => Ruleset::Pvp,
                    "rp" => Ruleset::Rp,
                    "rppvp" => Ruleset::Rppvp,
                    other => anyhow::bail!("unknown ruleset '{}' in market spec '{}'", other, spec),
                };
                Ok(Self {
                    flavor,
                    region,
                    ruleset,
                    realm: None,
                    faction,
                })
            }
            Flavor::ClassicEra => {
                if parts[2].is_empty() {
                    anyhow::bail!("empty realm in Classic Era market spec '{}'", spec);
                }
                Ok(Self {
                    flavor,
                    region,
                    ruleset: Ruleset::Pve,
                    realm: Some(parts[2].to_string()),
                    faction,
                })
            }
        }
    }
}

/// One normalized observation from a single source for (item_id, utc_day).
/// Prices are strictly positive integer copper per unit (never 0).
#[derive(Debug, Clone)]
pub struct RawObservation {
    pub source: SourceId,
    pub item_id: u32,
    pub utc_day: u32,
    /// Conservative unit price in integer copper (> 0).
    pub copper: u64,
    /// Optional observed quantity listed.
    pub qty: Option<u32>,
    /// Optional region sold-per-day in milli-units (e.g. 142 = 0.142/day).
    pub sold_per_day_milli: Option<u32>,
}

/// Metadata reported by a source fetch, preserved for attribution in SellThat.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SourceReport {
    pub id: SourceId,
    pub code: String,
    pub name: String,
    pub credit: String,
    pub url: String,
    pub fetched_at: u64,
    pub market_label: String,
    pub item_count: usize,
    pub observation_count: usize,
    pub status: String,
}

/// Aggregated daily price for one item on one UTC day across all contributing sources.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AggregatedDay {
    pub utc_day: u32,
    pub copper: u64,
    pub sources: Vec<SourceId>,
    pub high_spread: bool,
}

/// Normalized, aggregated item history ready to serialize into SellThat's compact Lua format.
#[derive(Debug, Clone)]
pub struct AggregatedItem {
    pub item_id: u32,
    pub days: Vec<AggregatedDay>,
    pub sources: Vec<SourceId>,
    pub latest_qty: Option<u32>,
    pub sold_per_day_milli: Option<u32>,
}

/// Complete normalized dataset for one market, ready for Lua export.
#[derive(Debug, Clone)]
pub struct NormalizedDataset {
    pub generated_at: u64,
    pub market: MarketSelection,
    pub sources: Vec<SourceReport>,
    pub items: Vec<AggregatedItem>,
    pub overlap_cells: usize,
    pub rejected_outliers: usize,
}

/// Collection of normalized datasets for one or more configured markets, exported into one OutsidePrices.lua.
#[derive(Debug, Clone)]
pub struct MultiMarketDataset {
    pub generated_at: u64,
    pub markets: Vec<NormalizedDataset>,
}

/// Maximum exact integer copper representable in Lua 5.1 / LuaJIT IEEE-754 numbers (`2^53 - 1`).
pub const MAX_LUA_COPPER: u64 = (1u64 << 53) - 1;

/// Converts Unix seconds (or milliseconds if `> 10_000_000_000`) into SellThat's UTC day number (`floor(ts / 86400)`).
pub fn unix_to_utc_day(ts_seconds: u64) -> u32 {
    let secs = if ts_seconds > 10_000_000_000 {
        ts_seconds / 1000
    } else {
        ts_seconds
    };
    (secs / 86_400).min(u32::MAX as u64) as u32
}

/// Selects the conservative representative copper price from a source's daily metrics:
/// `min(min_buyout, market_value)` when both exist, else whichever positive value is available.
pub fn conservative_copper(min_buyout: Option<u64>, market_value: Option<u64>, median: Option<u64>) -> Option<u64> {
    let valid = |v: Option<u64>| v.filter(|&x| x > 0 && x <= MAX_LUA_COPPER);
    match (valid(min_buyout), valid(market_value), valid(median)) {
        (Some(a), Some(b), _) => Some(a.min(b)),
        (Some(a), None, _) => Some(a),
        (None, Some(b), _) => Some(b),
        (None, None, Some(c)) => Some(c),
        (None, None, None) => None,
    }
}

pub fn now_unix() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs())
}

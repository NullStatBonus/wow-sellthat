# SellThat Companion

SellThat Companion is a cross-platform Rust app for **macOS, Windows, and Linux** that fetches and normalizes **World of Warcraft Forever** auction house price history from a **data source plugin** into a sibling data addon (`Interface/AddOns/SellThat_Data/OutsidePrices.lua`). SellThat loads that data on login or `/reload` for both **Vendors** and **Auction House** modes.

**Classic Era:** Data source plugins cover WoW Forever only, so the Companion cannot sync Classic Era prices. It skips Classic Era markets and leaves their data files unchanged. Classic Era players use Auctionator scans. `export` works on both clients.

## How Companion Works With SellThat

- **Single native binary** — Built with `clap` for the CLI and `eframe`/`egui` for the native GUI. Launch with no arguments or `--gui` for the visual interface, which asks only for your `Interface/AddOns` folder. Run subcommands (`sync`, `refresh`, `watch`, `export`, `plugins`, `status`, `radar`, `backtest`, `shuffles`, `arbitrage`, `seasonality`, `reset`) for headless scripts, `cron`, `launchd`, or Windows Task Scheduler.
- **Safe sibling data delivery** — Atomically writes `Interface/AddOns/SellThat_Data/OutsidePrices.lua` alongside `SellThat_Data_Vanilla.toc` and `SellThat_Data_Camelot.toc` (including macOS FUSE and network-mount compatibility), so neither game logouts nor SellThat addon updates overwrite your synced history.
- **Conservative prices** —
  - Prices are stored as integer copper per unit so projections are never overstated.
  - Timestamps normalize to UTC day numbers (`floor(unix_seconds / 86400)`).
  - The Companion takes `min(min_buyout, market_value)`, and the lower price when a day has more than one reading.
- **Live priority and Vendors fallback** — Inside SellThat, live Auctionator scans always win on any overlapping day while Companion fills missing historical days. At merchants, today's Companion quote (`age 0`) also serves as a fallback for non-grey **Profitable** checks when Auctionator has no quote from today, and any Companion price protects grey items from auto-sale even when Auction House mode is turned off.

## Build and Run

```bash
cd companion
cargo build --release
```

### Visual Interface (Default)

- **Theme** — Choose LTT Classic or one of the five themes of the addon at the bottom of the window. The Companion saves the choice.
- **Windows** — Release builds hide the console window automatically (`windows_subsystem = "windows"`). Pass `--debug` to open a diagnostic console that closes when the GUI exits.
- **Linux** — To add the Companion with its icon to your application menu, run this in the folder of the unpacked archive:
  ```bash
  install -Dm755 sellthat-companion ~/.local/bin/sellthat-companion
  install -Dm644 sellthat-companion.png ~/.local/share/icons/hicolor/256x256/apps/sellthat-companion.png
  install -Dm644 sellthat-companion.desktop ~/.local/share/applications/sellthat-companion.desktop
  sed -i "s|^Exec=.*|Exec=$HOME/.local/bin/sellthat-companion|" ~/.local/share/applications/sellthat-companion.desktop
  ```
- **macOS** — Release archives include `SellThat Companion.app` so launching from Finder opens no Terminal window. Run the CLI binary with `--debug` in a terminal for diagnostic logs.

```bash
cargo run --release
# Start with diagnostic console output
./target/release/sellthat-companion --gui --debug
```

### Command Line

Default flags target WoW Forever, US, PvE, Alliance.

```bash
# Sync default market (WoW Forever, US, PvE, Alliance)
cargo run --release -- sync

# Choose region, playstyle, faction, and Interface/AddOns folder
cargo run --release -- sync --flavor forever --region eu --ruleset pvp --faction horde --output "/path/to/Interface/AddOns"

# Sync multiple markets for alts across rulesets and factions into one OutsidePrices.lua (schema v2)
cargo run --release -- sync --market forever:us:pve:alliance --market forever:us:pve:horde
cargo run --release -- sync --all-profiles

# Refresh prices in the background, also when the window is closed
cargo run --release -- refresh on --every 60
cargo run --release -- refresh status
cargo run --release -- refresh off

# Sync on an interval while this command runs (default 60 minutes, minimum 15; the plugin can ask for more)
cargo run --release -- watch --interval-mins 60 --all-profiles

# Export realized ledger postings and daily gold-by-source history to CSV or TSV
cargo run --release -- export --format csv --out-dir ./exports
cargo run --release -- export --input /path/to/WTF/Account/ACCT/SavedVariables/SellThat.lua --format tsv --kind all

# Inspect an existing OutsidePrices.lua file
cargo run --release -- status --output ../SellThat_Data/OutsidePrices.lua

# Strategy analytics. All but `reset` and `--stack-listings` read live prices, so each run counts as a sync
cargo run --release -- radar --min-profit 10000 --min-margin-bp 3000
cargo run --release -- backtest --initial-gold 10000000 --max-hold-days 14
cargo run --release -- shuffles --require-velocity --min-profit 1000
cargo run --release -- arbitrage --min-profit 10000
cargo run --release -- arbitrage --item-id 2589 --stack-listings "500:1,500:1,500:1,500:1,500:1,1000:5"
cargo run --release -- seasonality --item-id 13468
cargo run --release -- reset --listings "500:10,700:10,1000:5" --target-unit 1000 --sold-per-day-milli 2000 --deposit-per-unit 50
```

A sync that gets no data does not replace your prices. When a request fails, the existing data file stays as it was and the Companion says what failed.

## Background Refresh

Turn on **Refresh prices in the background** in the window, or run `refresh on`. Your computer then starts a short check every 10 minutes. The check ends at once when no refresh is due. Nothing else keeps running, and the window can stay closed.

- The refresh uses the markets and the AddOns folder that you saved in the window.
- The game loads new prices at login or after `/reload`.
- After sleep or a restart, the first check does one refresh when it is due.
- SellThat must be installed in the AddOns folder. When it is not there, for example because the game drive is not connected, no request is sent and no folder is made.
- The time between refreshes is never shorter than the plugin allows.
- Only one sync runs at a time. A second one stops without a request.

| System | Job | Where to see it |
|---|---|---|
| macOS | LaunchAgent `com.nullstatbonus.sellthat-companion.refresh` | System Settings > General > Login Items & Extensions |
| Windows | Task `SellThat Companion Refresh` | Task Scheduler |
| Linux | systemd user timer `sellthat-companion.timer` | `systemctl --user status sellthat-companion.timer` |

**macOS and network drives:** macOS can ask if the Companion may use files on a network volume. Allow it. The Companion is not signed with an Apple developer account, so macOS can ask again after an update.

**Linux without systemd:** run `sellthat-companion watch --all-profiles` from your own scheduler or session.

**Remove the job:** turn the switch off, or run `refresh off`, before you delete the Companion. If the Companion is already gone, delete the job by hand:

```bash
# macOS
launchctl bootout gui/$(id -u)/com.nullstatbonus.sellthat-companion.refresh
rm ~/Library/LaunchAgents/com.nullstatbonus.sellthat-companion.refresh.plist
# Windows
schtasks /Delete /TN "SellThat Companion Refresh"
# Linux
systemctl --user disable --now sellthat-companion.timer
rm ~/.config/systemd/user/sellthat-companion.*
```

## Data Source Plugins

The Companion has no data source of its own. A plugin is a folder with `plugin.json` and `source.lua`.

1. Run `sellthat-companion plugins list`, or select **Open plugins folder** in the window. Put the plugin folder there.
2. Run `sellthat-companion plugins use <plugin-id>`, or choose the plugin in the window. Check the web hosts, then allow them.
3. Sync.

A plugin runs in a sandbox. It cannot read your files, and it can read only from the web hosts that you allowed. If a plugin changes its hosts, the Companion asks again.

To write a plugin, read the [plugin spec](plugins/spec/v1/README.md) and start from the [example](plugins/example). `plugins check` tests a plugin without a connection.

### Protection of Data Providers

A plugin cannot turn these rules off. The numbers are in [api.json](plugins/spec/v1/api.json).

- **Time between syncs:** at least 15 minutes, or longer when the plugin says so. The time counts for each web host and survives a restart.
- **Requests:** one at a time on one open connection, with at least 1 second between them. One sync sends at most 60.
- **No repeats:** the Companion reads each address once in a sync and never tries a failed request again. It asks only for changed data when the source supports that.
- **Busy source:** after 429 or 503 the sync stops. The next one waits as long as the source asks, up to 7 days.
- **Failed syncs:** each further failure doubles the wait, up to 24 hours. A good sync resets it.

## Attribution

The Companion and the game show the credit line and the link of the plugin that supplied the prices.

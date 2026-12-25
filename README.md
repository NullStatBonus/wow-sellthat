# SellThat

![SellThat Banner](docs/images/sellthat-banner.png)

SellThat helps you decide what to vendor, what to auction, and what to buy for resale after fees, deposits, and price traps, while tracking projected versus realized gold.

Built for **World of Warcraft Classic Era** (`11509`) and **World of Warcraft Forever** (`16001`) with localization in English, German, French, Spanish, Russian, and Simplified Chinese. SellThat works on its own at merchants and complements **Auctionator**, **SellThat Companion** (`SellThat_Data`), and **KeepThat**.

## Two Independent Modes

![SellThat Modes Guide](docs/images/sellthat-modes-guide.svg)

Both feature groups start **on**. Automatic Junk sales start **off**. Open `/st settings` under **Home** and toggle **Vendors** or **Auction House** independently without losing saved preferences.

- **Vendors only** — Turn off **Auction House** to keep merchant review, optional Junk auto-sale, and receipts active while hiding all auction reports, tabs, and reminders. With Auction House off, typing `/st` or clicking the minimap button opens Settings directly, while Auctionator scan updates, Companion data, and KeepThat protections stay active for vendor checks.
- **Auction House only** — Turn off **Vendors** to stop merchant popups and pending Junk auto-sales while keeping Today, Sell, Buy to Resell, Buy to Vendor, Finance, and auction house tools active.
- **Both modes on** — Use merchant safety checks and full auction trading together with shared price history and KeepThat locks.

## Quick Start

1. **Install the addon** — Copy the `SellThat/` folder into your game's `Interface/AddOns/` folder (`_classic_era_` or `_forever_`). Install **Auctionator** for live scans and one-click staging, and optionally install **KeepThat** to protect kept items.
2. **Load price history (optional for ordinary Junk, required for non-Junk profit checks and trading)** —
   - **In game** — Open the Auction House and run an Auctionator **Full Scan**.
   - **Offline history (WoW Forever only)** — Run **SellThat Companion** (macOS, Windows, Linux), select your `Interface/AddOns` folder, sync your market into `SellThat_Data`, and type `/reload` in game.
3. **Open SellThat** —
   - Visit any merchant to review **Junk**, **Profitable**, **Held**, and **Sold** stacks beside the merchant frame.
   - Click the **Minimap button** (or Blizzard's Addon Compartment menu), click the **SellThat** tab at the Auction House, or type `/st` in chat.

## What You Get

### Vendors Mode

- **Four focused tabs** — **Junk** (cleared Junk ready to sell), **Profitable** (non-Junk items where vendor payout beats both today's auction net and recorded purchase cost), **Held** (price warnings and locked items), and **Sold** (newest-first confirmed sales for the current visit).
- **Sold** — See direct **Player** sales and **SellThat** sales together. Signed amounts compare each vendor payout and the visit total with estimated auction proceeds after fees.
- **Junk background mode** — Enable **Auto-sell Junk on open** (off by default) and optionally turn off **Show at merchants** to auto-sell cleared Junk once per merchant visit without opening the SellThat side window.
- **Junk protection** — Gray items, including gray gear, qualify by default. SellThat keeps appearances you have not collected. White items are included for new profiles: Miscellaneous junk, and trade goods that auctions pay no more for than a merchant. White gear is a separate option under **Vendors**, and tools are always kept. A white item that auctions clearly pay more for stays in Held. Sales that rest on a judgment are marked **Check** and stay within **Buyback**. Quest items and quest starters are excluded. Verified sales or sustained, profitable auction activity move items to Held. A single inflated listing cannot do that.
- **Verified receipts** — Before selling a stack, SellThat rechecks the open merchant, combat state, bag slot, item count, and protections, then waits for both the slot to clear and your gold to rise by the exact payout before logging the sale in **Sold** and chat.

### Auction House Mode

- **Today and Sell (Your Bags)** — Opens to a **Today** plan comparing bag sales, vendor deals, and resales. Evaluates bag stacks against daily trends (median and MAD outlier filtering) after auction cuts, deposit burn, and cost basis, avoids undercutting 1 to 2 unit bait listings when order-book data is loaded, and stages stacks in Auctionator Selling for your confirmation.
- **Buy to Resell (Market Flips)** — Finds undervalued items using margin limits for liquid goods and 70% or less of trend for slower items, guarded against falling markets, supply walls, 7-day floors, and deposit burn. Applies a 20% single-item concentration cap minus held lots, auto-ignores chronic ledger losers, caps unverified-demand flips at 1 unit (`UNVERIFIED DEMAND (MAX 1)`), runs **Quick Scan** on up to 30 priority items, monitors **Live Changes**, and writes `SellThat: Flips` and `SellThat: Watchlist` in Auctionator.
- **Buy to Vendor** — Lists items priced below verified NPC vendor sell value alongside curated limited-stock NPC recipes that resell on the Auction House, plus a throttled live vendor-price learner (`/st learnvendor`).
- **Finance and Portfolio** — Compare vendor and auction activity side by side in `/st`. At the auction house, Finance opens with auctions selected. Switch sources at any time. SellThat tracks daily gold by source from real `GetMoney` changes, matches postings against real seller mail invoices, compares projected versus realized profit by strategy, highlights top winners and capital traps, and summarizes realm net worth across characters (`/st portfolio`).
- **One-Button Daily Routine (`SellThatActionBtn`)** — Hardware-click macro (`/st macro`) that steps one press at a time through mail collection, verified merchant vendor-flip sales, anti-churn auction cancels, bag staging, and shopping list searches.
- **Conservative math** — Fees round up, projected prices round down, unknown auction houses assume the 15% neutral cut, external market velocity is discounted to a 25% share, and missing values stay *unknown* instead of zero.

## SellThat Companion (Optional Desktop App)

A lightweight cross-platform Rust app (`companion/`) with a native window, an optional background refresh and a CLI for macOS, Windows, and Linux. It syncs **WoW Forever** auction history from a data source plugin into the sibling `SellThat_Data` addon so addon updates never overwrite your market history. Live Auctionator scans always win for today's prices, while today's Companion quotes serve as a fallback for vendor checks when Auctionator has no quote from today.

The Companion has no data source of its own. Add a [data source plugin](companion/README.md#data-source-plugins) first. Plugins cover WoW Forever only, so the Companion cannot sync Classic Era prices. Classic Era players use Auctionator scans. The finance export works on both clients.

```bash
cd companion
cargo build --release

# Launch the visual interface
./target/release/sellthat-companion

# Sync one or multiple markets into SellThat_Data
./target/release/sellthat-companion sync --output "/path/to/World of Warcraft/_forever_/Interface/AddOns"
./target/release/sellthat-companion sync --market forever:us:pve:alliance --market forever:us:pve:horde

# Refresh prices in the background, also when the window is closed
./target/release/sellthat-companion refresh on --every 60

# Export realized ledger and daily gold-by-source history to CSV or TSV
./target/release/sellthat-companion export --format csv --out-dir ./exports
```

See [companion/README.md](companion/README.md) for all commands and options.

## Slash Commands

| Command | Action |
|---|---|
| `/st` or `/sellthat` | Toggle the report window (opens Settings when Auction House is off) |
| `/st settings` | Open Home to switch features on or off and choose a strategy |
| `/st settings vendors` / `/st settings auctions` | Open Vendors or Auction House preferences |
| `/st set <key> <value>` / `/st get [key]` | Change or inspect settings such as `vendorsenabled`, `auctionsenabled`, or `budget 50g` |
| `/st scan` | Sweep current Auctionator and Companion price data |
| `/st quickscan` or `/st qs [item or stop]` | Refresh live Auction House prices for up to 30 priority items or one item |
| `/st list` | Write qualifying buys to Auctionator's `SellThat: Flips` shopping list |
| `/st watch [item]` / `/st unwatch <item>` | Pin or remove an item on your 20-item Watchlist |
| `/st cancel` | Check active auctions for meaningful undercuts |
| `/st snipe` | Evaluate the currently loaded Auction House page for buyout and ending-soon bid snipes |
| `/st npc [all]` | List zone-grouped limited-stock NPC recipes to restock |
| `/st learnvendor` | Run throttled live vendor sell-price learning for scanned Auction House items |
| `/st history [itemID]` | Review recent recorded picks, reposts, and follow-up price checks |
| `/st bought <item> <count> <total>` | Record a manual purchase cost basis |
| `/st portfolio` | Show realm net worth and cross-character inventory summary |
| `/st macro` | Create the `/click SellThatActionBtn` hardware-click macro |
| `/st audit` | Verify ledger and gold-by-source consistency |
| `/st status` | Show the active features and the next step |
| `/st debug` | Check continuous recording |
| `/st log` | Search the last 200 diagnostic events and preview a support summary or shareable events |
| `/st log clear` | Ask to clear only the diagnostic history |
| `/st help` | Print command summary and minimap shortcuts |

**Minimap shortcuts** — Left-click opens the report (or Settings when Auction House is off). Right-click opens Settings. Shift-click sweeps prices when Auction House is on. Drag moves the button around the minimap ring.

## Documentation and Attribution

- **[User Guide](docs/user-guide.md)** — Actionable steps, examples, safe defaults, and troubleshooting for both Vendors and Auction House modes.
- **[Addon Listing Copy](docs/listing.md)** — Platform-ready CurseForge, Wago Addons, and GitHub copy, upload metadata, image usage, and license notes.
- **[Companion Guide](companion/README.md)** — CLI and GUI usage for `SellThat Companion`.
- **[AH Strategies](docs/ah-strategies.md)** — Strategy rules, outlier defense, and whale-protection design.
- **[Third-Party Credits](THIRD_PARTY.md)** — Attribution for LibThatThat-1.0, LibStub, Luau and mlua.
- **[Changelog](CHANGELOG.md)** — Release notes by version.
- **[Contributing](CONTRIBUTING.md)** and **[Security](SECURITY.md)** — How to report a bug, propose a change, or report a vulnerability.
- **[License](LICENSE)** — MIT for the addon and Companion. Embedded libraries keep their own notices under `SellThat/Libs/`.

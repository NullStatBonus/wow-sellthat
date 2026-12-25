# Auction house strategies for SellThat

Research date 2026-12-08. Goal from the author: maximize gold, keep it SIMPLE, ignore anomalies, put individual settings in Custom only. Claims marked **[unconfirmed]** could not be checked on a primary source. Fees and deposits stay in `openspec/specs/profit-rules/spec.md`; this file never restates them.

## What our data is

- Auctionator gives one scanned price per item (`GetAuctionPriceByItemID`, the lowest buyout it saw), its age in days (nil past 21). Its vendor price is a merchant buy price: not used. It does not give the listing list, the quantity, sale rate or sold per day through `API.v1`.
- Auctionator keeps about 21 days of history, one low price per item per day, in its saved variables (secondary sources: CurseForge "Auctionator: Price History & Trends" and a legacy-wow page; the exact stored fields **[unconfirmed]**, the guarded read belongs in `Integrations/Auctionator.lua`). Consequence: we never see the listing distribution, so we cannot trim the most expensive listings of a scan inside our addon. Our one input per day is already a minimum, which is the easiest number to lie (one bait listing, or one lone absurd listing when stock is thin). All outlier defense must happen across days, not across listings.
- Our own sources of truth: mail invoices (what sold, for how much, and what expired), bags, money. From invoices we can compute our own per-item sale rate (sold vs expired) after a few postings.
- Both clients: price and age are the same on Classic Era and Forever (probe on Forever: Auctionator 351, `docs/contracts.md` of KeepThat). Invoices and `GetMoney` exist on both. Only the posting API differs, and SellThat does not post.

## Strategies

Impact ratings are my judgment from the sources, not measured.

### 1. Sell from bags: AH vs vendor, priced at trend
- **What:** For each bag item, compare the net AH proceeds at the trend price with the vendor price and show the larger.
- **Evidence:** Universal baseline in every guide read; the Lazy Goldmaker advises a floor so you never post below what vendoring yields (https://thelazygoldmaker.com/goldmaking-in-classic-some-ideas-when-just-starting-out, and a reader comment there). Mark as widely recommended, no single authoritative quote.
- **Data:** Auctionator price, age, vendor price, our history. Both clients: yes.
- **Risk:** Low. Deposit is lost on expiry; thin or stale markets are the danger.
- **Effort:** Very low. **Impact: high for most players** (zero capital, every item they already own).
- **Simple form:** One list, "Sell on AH" / "Vendor" / "Hold (price unreliable)", with net gold per item and per stack. No settings.

### 2. Reselling below market value (flipping)
- **What:** Buy a listing well under the item's normal price and resell at the normal price.
- **Evidence:** The most-cited AH method. Thresholds: buy at about 80% of market value and sell at about 100% (Lazy Goldmaker, https://thelazygoldmaker.com/classic-goldmaking-material-flipping-introduction); "below 70%" of market value as a rough shopping rule (same site); 50-70% or vendor price for snipes (https://classicmmo.com/wow-classic-flipping-guide-high-profit-items/, a commercial guide, weaker source). Target items: herbs, ore, cloth, enchanting materials, raid consumables.
- **Data:** a trusted trend price and a liquidity signal. Trend: yes on both. Sale rate: from our own invoices or SellThat Companion.
- **Risk:** Medium: capital locked in slow items, deposits on expiry, manipulation (bait listings, inflated averages), farmer dumps after reset.
- **Effort:** Medium (scan, buy, post). **Impact: high** for players with capital; the 5% cut means a buy at 70% leaves roughly 25% net margin before deposit.
- **Simple form:** "Buy to resell" list: item, buy-at price, expected sell price, net profit, budget fit. Written to an Auctionator shopping list. Fixed rule: buy only at 70% of trend or lower (the cautious end of the 70-80% community band).

### 3. Vendor flipping (buy under vendor price)
- **What:** Buy auctions listed below the NPC vendor price and sell them to the vendor.
- **Evidence:** Called "low profit but completely mindless" in a Lazy Goldmaker comment; recommended as the safest start in beginner guides (2upskill, https://2upskill.com/wow-forever-auction-house-flipping-strategy-guide-2026-fresh-economy-secrets/ , weak source). A common sniper rule is "max price = vendor price minus 1 copper".
- **Data:** vendor price, current price. Auctionator's vendor cache (`GetVendorPriceByItemID`) holds merchant buy prices, not vendor sell prices; SellThat does not use it. The sweep knows no vendor sell price, so it finds no vendor flips until one is known another way. Both clients: yes. Needs a fresh scan (price age 0-1 day) since another buyer takes the deal first.
- **Risk:** Very low (guaranteed exit) but small gold and fast competition.
- **Effort:** Low. **Impact: low** per item, fine for starters.
- **Simple form:** Same Buy list; items whose price is below vendor price after the cut get a "vendor" tag and need no trend (the exit is known). No extra setting.

### 4. Post at market value, not race to bottom
- **What:** List at the normal price; do not chase the lowest listing down.
- **Evidence:** Lazy Goldmaker: "I do not aim to be the cheapest auction, but to get a decent number of sales by posting at a reasonable price" (flipping intro, URL above). The same author posts at the current price and undercuts in about 95% of cases, as long as it stays profitable. So the advice is: undercut slightly, never below a floor.
- **Data:** trend, current price, vendor floor. Yes.
- **Risk:** Low. **Effort:** Low (Auctionator does the posting). **Impact: medium** (protects margin on every sale).
- **Simple form:** Show "Suggested price" = the current lowest price minus 1 copper, but never more than the trend and never below the profit floor; if current is under 85% of trend, show "Hold" (a crash is more often a dump than a new normal).

### 5. Market reset
- **What:** Buy all cheap supply of a bottleneck item and relist higher.
- **Evidence:** Appears in classicmmo (commercial guide), with warnings about cartels, bots and farmers. Weak source.
- **Data:** listing counts, which we do not have. **Risk: high. Effort: high. Impact: high but fragile.** Leave out.

### 6. Crafting and transmute margins
- Lazy Goldmaker: minimum price 120% of crafting cost (https://thelazygoldmaker.com). Needs recipes and reagent prices, a separate product. **Out of scope.** SellThat may later reuse its trend for reagents.

### 7. Farming high-value items
- Cloth, herbs, ore farming recommended (argonautsinteractive.com, weak source). Not an AH algorithm. **Out of scope.** The Sell list already values what the player loots.

### 8. Timing: raid reset, weekends, day of week
- Reset-linked consumable demand is widely claimed. The only data analysis found (https://wowauctionhouse.com/guides/weekly-price-cycles/, 600 items, 16 weeks) says the weekday tilt is 2-3%, smaller than the 5% cut, with the cheapest day not repeating. A longer raid-tier cycle (prices rise in the first weeks of a tier) is reported by one older analysis **[unconfirmed]**. **Leave out** of defaults; the trend already adapts.

### 9. Bulk commodities vs low-volume high-value items
- Guides favor steady-demand bulk items (herbs, mats, consumables) because deposits are low and sales are frequent, and warn that expensive BoE gear can sit for weeks (classicmmo). For us: rank by profit per deposit-at-risk and demand proof, so low-volume items need more days of data. **Include as a built-in rule, not a setting** (see below).

### 10. Liquidity: sale rate and sold per day
- Experienced traders add a sale-rate condition to every shopping rule. We cannot read region sale rate in-game. We can: (a) count our own sold/expired invoices per item; (b) read sold per day from SellThat Companion data.
- **Simple form:** When no sale data exists, mark **"UNVERIFIED DEMAND (MAX 1)"** prominently in warning color, cap the planned buy quantity to 1 unit, and enforce `Rules.PositionSize` (20% single-item cap, liquidity cap, and held-lot deduction) across all market flips. With data: hide items under 0.1 sold per day, apply a conservative prior deposit burn when personal ended postings are fewer than 3, and discount external market velocity to a 25% competition share.
- **Companion CLI (`sellthat-companion`):** Exposes `radar`, `backtest` (honest 1-unit/tier fills, daily deposit burn, and separate terminal cash vs. liquidation value), `shuffles` (velocity- and cut-gated deterministic conversions), `arbitrage` (tier-walked Era stack repacking and cross-faction spreads), `seasonality` (hold-out week validated), and `reset` (scenario calculator with clearing-horizon and deposit carry risk).

## Ignore anomalies: the price algorithm

Rule: no single listing, scan or day may raise a price. A higher price is believed only when most days agree.

**Per scan (one value per day).** Auctionator's value is already the lowest listing. `Prices.Add` stores one value per item per day (the latest read on that day replaces an earlier read, matching `Rules.Normalize`). We never use a listing-level trim inside the addon, because Auctionator gives no listing list; order-book depth (`vwap15`, `depth20`, `min_tier_qty`, `bait`) comes from SellThat Companion. If Auctionator reports age greater than 1 day, the value belongs to an older day; store it under the day it was seen, not today.

**Per item, lookback (default 14 days).**
1. Collect daily values for the last 14 days. Need at least 5 distinct days, else the price is "unknown" (nil with reason), never 0.
2. m = median of the daily values. MAD = median of |value - m|. Scale s = max(1.4826 * MAD, 0.05 * m). The floor stops a flat history from rejecting every change.
3. Discard days outside m ± 3 * s (the standard robust cutoff; 3 scaled MADs is the usual choice). Keep the rest. If fewer than 4 days remain, the price is "unreliable".
4. Trend = median of the kept days. Median, not mean, so up to 49% of days can be wrong without moving it.
5. Spread = s / m. If spread above 0.35, the item is "volatile": show it in Sell only with the lower of trend and current price; never put it in Buy.

**Which price we project.**
- Sell: expected price = min(current price, trend). A lone high current price is capped by the trend; a crash is not hidden (conservative, fits "never overstate").
- Buy: need current price <= 70% of trend, and the current price must be fresh (age at most 1 day). A one-day dip that is below trend by more than 3 s while trend itself holds is exactly the flip we want; but a drop that also appears in 3 of the last 5 days is a new normal, so the trend will follow and the flip vanishes (correct).
- Sell-side upside: expected price may use a value above trend only when at least 7 of 14 days (more than half, which is what the median already requires) and at least 3 of the last 5 days show it. In practice, the median reaches there on its own after about 7 days. A single high day never counts. A single high listing never counts, because we only see minimums.
- Buy-side evidence for believing a high price: the same rule, plus our own invoices: 2 or more sales of the item at that level count as strong evidence and can shorten the requirement to 3 days.

**Why these numbers.** 14 days is a common market-value window and stays inside Auctionator's 21-day retention. 5 minimum days is the smallest sample where a median and MAD mean anything (with 3 points a MAD is almost always 0). Median/MAD is the standard robust pair; a single outlier distorts a mean and standard deviation. 70% is the cautious end of the community 70-80% band; after the 5% cut it leaves room for deposit and a failed sale.

**Limits we accept.** We see only minimums, so a long run of bait listings in one market looks like a real low price; the MAD cut handles short runs, not a sustained manipulation (the classicmmo guide lists this risk). Thin markets (a single listing for days) give a flat history and a high price we cannot distinguish from a real one; the Buy list therefore requires the sale-speed gate above.

## Ranking and decision table

**Default methodology: "Sell at trend, buy at 70% of trend"**, built on one robust trend price per item. It is the same market-value anchor the Lazy Goldmaker and the Classic guides use, with one rule for selling and one for buying. Reason: strategy 1 makes gold for every player with no capital; strategy 2 adds the biggest known extra with a fixed rule.

| Strategy | Include? | Default / optional | Why |
| --- | --- | --- | --- |
| 1 Sell from bags, AH vs vendor, at trend | Yes | Default | Zero capital, every player, uses data we have |
| 2 Buy below 70% of trend (flipping) | Yes | Default for players who enter a budget | Largest extra gold; fixed rule, sale-speed gate |
| 3 Vendor flipping | Yes, as a tag inside 2 | Default (no separate mode) | Known exit, no trend needed; small but safe |
| 4 Post at market, not race to bottom | Yes, as the "Suggested price" and "Hold" line | Default | Protects margin; no posting by us |
| 10 Sale-speed gate (own invoices, optional Companion data) | Yes | Gate default; Companion data optional | Prevents buying items that do not sell |
| 9 Bulk vs low-volume | Yes, as a built-in sort and gate | Default | No setting needed |
| Finance (gold by source) | Yes | Default | Already in scope; measures the result |
| 5 Market reset | No | Not offered | Needs listing counts; high risk |
| 6 Crafting margins | No | Not offered | Different product |
| 7 Farming | No | Not offered | Not an AH algorithm |
| 8 Timing and reset days | No | Not offered | Weak evidence, below the 5% cut |
| Custom (lookback, 70%, min days, volatility cut) | Yes | Optional (Custom only) | Same constants as above, exposed |

## Sources

The Lazy Goldmaker posts (links above), classicmmo.com flipping guide, wowauctionhouse.com weekly price cycles, argonautsinteractive.com, 2upskill.com, KeepThat `docs/contracts.md` (Auctionator probe). Not read: the r/woweconomy wiki (search found no page), Undermine Exchange market-value pages, Auctionator's own API source (GitHub raw paths returned 404). Playwright was not needed because WebFetch read the pages.

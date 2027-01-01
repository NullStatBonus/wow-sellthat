# profit-rules Specification

## Purpose

Defines every money calculation SellThat shows or stores. The rules are written before any code and are the single source of truth: `shared/Model/Rules.lua` implements them, `tools/oracle.py` implements them a second time independently, and `tests/test_rules.lua` checks both agree on every golden vector. Prototypes and the shipped addon SHALL call `Rules` and SHALL NOT compute fees, trends, profit or margins anywhere else.

The guiding principle is **never overstate a projection**: when a rule must round or guess, it rounds or guesses against the player's profit. Realized numbers come only from the game's own records (mail invoices, money deltas) and are never rounded.

## Requirements

### Requirement: Money is integer copper
Every stored or computed amount SHALL be an integer number of copper, 0 or more and below 2^53. A value that is not such an integer SHALL be treated as unknown (`nil`), never as 0. Rates SHALL be integer basis points (1 bp = 0.01%). Division SHALL use integer arithmetic with an explicit rounding direction; floating-point percentages SHALL NOT be stored.

#### Scenario: Unknown price
- **WHEN** Auctionator returns nil, 0, a negative number, a fraction or a non-number for a price
- **THEN** the price is unknown, and every result that depends on it is unknown with a reason

### Requirement: Auction house cut
The projected cut on a sale SHALL be `ceil(sale × cutBp / 10000)`. The cut rate SHALL be 500 bp at a faction auction house and 1500 bp at a neutral (Blackwater) auction house. When the house type is unknown, the rate SHALL be 1500 bp and the result SHALL carry `worstCaseHouse = true`.

#### Scenario: Faction house
- **WHEN** a stack sells for 1g 60s (16000 copper) at a faction house
- **THEN** the projected cut is 800 copper and the projected net is 15200 copper

#### Scenario: Rounding against the player
- **WHEN** an item sells for 19 copper at a faction house
- **THEN** the projected cut is 1 copper (0.95 rounded up)

### Requirement: Deposit
The deposit SHALL come from the client's own deposit function whenever it exists and answers. Otherwise SellThat SHALL estimate it as `max(minDeposit, ceil(vendorUnit × qty × durationBp × houseMultiplier / 10000))`, with durationBp 500 (2 h), 2000 (8 h) and 6000 (24 h), houseMultiplier 1 (faction) or 5 (neutral, and unknown), and `minDeposit` per client (default 100 copper, the WoW Forever launch floor). An estimated deposit SHALL carry `estimated = true`. A deposit is refunded on a sale, so it SHALL NOT reduce projected profit on a sale; it SHALL be reported as **deposit at risk**.

#### Scenario: Client function missing
- **WHEN** the client has no deposit function, the vendor price is 461 copper, quantity 1, 8 hours, faction house, minDeposit 0
- **THEN** the estimated deposit is 93 copper (92.2 rounded up) with `estimated = true`

### Requirement: Price observations
A price observation SHALL be `{ day, copper }`, where `day = floor(serverTime / 86400)`. One observation per item per day SHALL be kept; a later observation on the same day replaces the earlier one. Observations with an unknown price SHALL NOT be stored.

The **daily value** of an item on a day SHALL be one value: the median of that day's observations (even count: `floor((a + b) / 2)` of the two middle values), or the single observation. The robust trend ("Robust trend price") SHALL read daily values; the current price still SHALL be the newest observation.

#### Scenario: Several scans on one day
- **WHEN** three observations on one day read 1000, 1200 and 9000 copper
- **THEN** the daily value of that day is 1200 copper

### Requirement: Current price
The current price SHALL be the newest observation whose age (`today − day`) is at most `maxAgeDays` (default 1). An older newest observation SHALL make the current price unknown with reason `stale`. SellThat SHALL NOT project from stale data.

#### Scenario: Scan from three days ago
- **WHEN** the newest observation is three days old and maxAgeDays is 1
- **THEN** the current price is unknown with reason `stale`, and the item appears in no report as an opportunity

### Requirement: Plain trend price (legacy)
The plain trend price, `Rules.Trend`, is kept for the builds that have not adopted the robust trend. It SHALL be the median of the daily prices whose day lies in `[today − windowDays + 1, today]` (default windowDays 14), and SHALL need at least `minPoints` of them (default 3). For an even count the median SHALL be `floor((a + b) / 2)` of the two middle values. Fewer points SHALL make the trend unknown with reason `few points`.

#### Scenario: Even number of days
- **WHEN** the window holds 100, 101, 300 and 9000 copper
- **THEN** the trend is 200 copper

### Requirement: Robust trend price
The robust trend, `Rules.RobustTrend`, SHALL be computed from the daily values whose day lies in `[today − lookback + 1, today]` (lookback default 14), as follows, all in integer copper:
1. `m` = the median of the daily values; `MAD` = the median of `|value − m|` (both medians round down for an even count).
2. The scale is `s = max(1.4826 × MAD, 0.05 × m)`, held exactly as `s × 10000 = max(14826 × MAD, 500 × m)`. The 5% floor stops a flat history from rejecting every change.
3. A day SHALL be kept when `|value − m| × 10000 ≤ 3 × (s × 10000)` (on the border it is kept); a day outside `m ± 3s` is dropped.
4. The trend SHALL be the median of the kept days.
5. The spread SHALL be `s / m`, returned as `spreadBp = ceil(s × 10000 / m)` bp (rounded up, so a spread is never understated). The conservative lower quartile of sorted kept days SHALL be returned as `p25 = keptSorted[max(1, floor((#keptSorted + 3) / 4))]` (1-based index; `nil` when no days are kept).
6. When fewer days are kept than the required price-day count (`minDays`, default 5), the trend SHALL be unknown (`nil`) with reason `few points`; the kept-day count, `p25` and the spread are still returned, and the kept-day count is what a confidence gate SHALL compare with the player's required price days. With no day in the window the reason is `few points` as well.
A daily value of 9×10^10 copper or more SHALL make the trend unknown with reason `too large`, so `14826 × MAD` stays below 2^53.

#### Scenario: One spike is ignored
- **WHEN** 13 of the 14 daily values are 1000 copper and one is 8000 copper
- **THEN** `m` is 1000, MAD is 0, `s` is 50 copper, the 8000 day is dropped, 13 days are kept, the trend is 1000 copper and `spreadBp` is 500

#### Scenario: A sustained rise is believed
- **WHEN** 8 of the 14 daily values are 8000 copper and 6 are 1000 copper
- **THEN** `m` is 8000, MAD is 0, the six 1000 days are dropped, 8 days are kept and the trend is 8000 copper

#### Scenario: Too few days
- **WHEN** only 3 days have a value (all 1000 copper) and `minDays` is 5
- **THEN** the trend is unknown with reason `few points` and 3 days are kept

#### Scenario: A flat history uses the 5% floor
- **WHEN** 13 daily values are 1000 copper (MAD is 0) and the last is 1150 copper
- **THEN** `s` is 50 copper, the border is 150 copper, 1150 is kept and the trend is 1000 copper
- **AND WHEN** the last is 1151 copper
- **THEN** it is dropped

### Requirement: Expected sale price
The expected unit sale price for an item the player owns SHALL be `min(current, trend)` when both are known. When only the current price is known, it SHALL be the current price and the result SHALL carry `provisional = true`. When the current price is unknown, the expected price SHALL be unknown. For an item with a recorded purchase, the requirement "Current price before a purchase" SHALL apply first.

#### Scenario: Current below trend
- **WHEN** the current price is 500 copper and the trend is 400 copper, with no recorded purchase
- **THEN** the expected unit is 400 copper and it is not provisional

#### Scenario: No trend yet
- **WHEN** the current price is 500 copper and the trend is unknown, with no recorded purchase
- **THEN** the expected unit is 500 copper with `provisional = true`

### Requirement: Cost basis
The cost basis of an owned item SHALL be the unit price SellThat recorded when the player bought it at the auction house, when one is recorded; otherwise the item's vendor sell price (what the player gives up by not vendoring it). An unknown vendor price SHALL make the basis unknown. A vendor price of 0 (cannot be vendored) SHALL be a basis of 0.

#### Scenario: Known acquisition cost
- **WHEN** a unit bought for 70 copper has a vendor value of 20 copper
- **THEN** the basis is 70 copper

### Requirement: Sell projection
For an owned stack: `netUnit = expectedUnit − ceilCut(expectedUnit)`, `profit = (netUnit − basisUnit) × qty`, `basisTotal = basisUnit × qty`. The cut SHALL be computed per unit and multiplied, which is never lower than the cut on the stack total. When optional `vendorUnit` is given as valid copper, `vendorIsBetter = (netUnit ≤ vendorUnit)` regardless of `basisSource` (so purchased items are also compared against vendoring today); otherwise `vendorIsBetter = (basisSource == "vendor" and netUnit ≤ basisUnit)`.

#### Scenario: Better at a vendor
- **WHEN** expectedUnit is 1g 60s, the vendor price is 1g 55s and the house is a faction house
- **THEN** netUnit is 1g 52s, profit is −300 copper per item, and `vendorIsBetter = true`

### Requirement: Buy rule
An item SHALL qualify for **Buy** by one of two routes, decided by `Rules.BuyRoute`:
- **Market route.** The buy price SHALL be from today (age 0, stricter than the one day the strategy allows, and the same as "Flip projection"). An unknown trend or an unknown spread SHALL never take it.
  - **Calm items (`spreadBp ≤ 3500`):** `sellTarget = trend`.
  - **Liquid volatile exception (`3500 < spreadBp ≤ 5000`):** Allowed ONLY when `soldPerDayMilli ≥ 5000` (5+ sales/day), `keptDays ≥ 7`, and `p25` (the lower 25th percentile of kept prices from `Rules.RobustTrend`) is a valid price; in that case `sellTarget = min(trend, p25)`. Otherwise a volatile item SHALL never take the market route (`reason = "volatile"`).
  - **Buy price cap:** When `minMarginBp` (`0..100000` bp) is provided AND `soldPerDayMilli ≥ 1000` (1+ sale/day), the maximum buy price SHALL be derived from the player's margin goal plus a 500 bp (5%) slippage buffer: `maxBuy = floor((sellTarget − ceilCut(sellTarget, cutBp)) × 10000 / (10000 + minMarginBp + 500))` (`reason = "above buy limit"` when exceeded). Otherwise (slow or unknown-speed items), the buy price SHALL be at most `BUY_RATIO` of `sellTarget`, `BUY_RATIO = 7000` bp (70%), compared as `buyUnit ≤ floor(sellTarget × 7000 / 10000)` (`reason = "above 70% of trend"` when exceeded).
- **Vendor route** (the vendor-flip tag). When the buy price is below the vendor price (`buyUnit < vendorUnit`; a vendor sale has no cut), the item SHALL qualify with the tag `vendor`, with no trend and no volatility needed, because the exit is known. When both routes apply, the route with the larger net per unit SHALL win and the vendor route SHALL win a tie (no cut, no deposit).
The result SHALL carry the route, the sale unit (`sellTarget`, or the vendor price) and its cut rate (the house rate, or 0 for the vendor route). The projected profit SHALL come from "Flip projection" with that sale unit and cut rate. The rule says nothing about profit or margin; "Margin and qualification" still applies after it.

#### Scenario: Missing spread
- **WHEN** a price is fresh but the spread is unknown
- **THEN** the market route is unavailable

### Requirement: Executable batch quantity
`Rules.BatchQty({ listedQty, soldPerDayMilli, depth20 (optional), minTierQty (optional), bait (optional), maxDays (optional, default 2), maxBatch (optional, default 20) })` SHALL compute the conservative lot size for evaluating a market flip's batch profit. When `bait` is `true`, it SHALL cap the batch to `min(2, minTierQty or 1)` (never sizing a full stack against a 1–2 unit bait listing). When `soldPerDayMilli` is unknown or below 1000 (1 sale/day), it SHALL return `1`. Otherwise let `avail = minTierQty` when positive copper, else `depth20` when positive copper, else `listedQty` when positive copper, else `1`; let `liq = max(1, floor(soldPerDayMilli × maxDays / 1000))`; and return `max(1, min(avail, liq, maxBatch))`.

#### Scenario: Fast commodity batch size
- **WHEN** `listedQty` is 100, `soldPerDayMilli` is 10000 (10/day), `maxDays` is 2, and `maxBatch` is 20
- **THEN** `BatchQty` returns 20

#### Scenario: Slow item stays single unit
- **WHEN** `listedQty` is 50 and `soldPerDayMilli` is 500 (0.5/day)
- **THEN** `BatchQty` returns 1

#### Scenario: Exactly 70%
- **WHEN** the trend is 10000 copper, the spread is 500 bp and the buy price from today is 7000 copper
- **THEN** the market route applies; at 7001 copper it does not

#### Scenario: Fast calm item uses margin-driven cap
- **WHEN** `trend` is 10000, `spreadBp` is 500, `cutBp` is 500, `minMarginBp` is 1000, and `soldPerDayMilli` is 2000
- **THEN** `maxBuy` is `floor(9500 × 10000 / 11500) = 8260`, so 8260 passes and 8261 fails with `above buy limit`

#### Scenario: Liquid volatile item uses 25th-percentile resale
- **WHEN** `trend` is 10000, `p25` is 7500, `spreadBp` is 4500, `keptDays` is 8, `soldPerDayMilli` is 6000, `cutBp` is 500, `minMarginBp` is 1000, and `buyUnit` is 6000
- **THEN** the market route applies with `sellUnit = 7500` (not 10000)

#### Scenario: Volatile item
- **WHEN** the trend is 10000 copper, the buy price is 1000 copper and the spread is 3501 bp
- **THEN** the item has no route (reason `volatile`); at 3500 bp the market route applies

#### Scenario: Vendor flip without a trend
- **WHEN** the trend is unknown, the buy price from today is 500 copper and the vendor price is 800 copper
- **THEN** the route is `vendor`, the sale unit is 800 copper and the cut rate is 0

#### Scenario: Yesterday's price
- **WHEN** the buy price is 1 day old
- **THEN** there is no route (reason `buy price not from today`)

### Requirement: Volatile item
An item SHALL be **volatile** when its spread is above 3500 bp. A volatile item stays in Sell with the expected price `min(current, trend)` and SHALL NOT take the market Buy route.

#### Scenario: Volatility boundary
- **WHEN** the spread is exactly 3500 bp
- **THEN** the item is below the volatility trigger

### Requirement: Suggested price
`Rules.SuggestPrice` SHALL turn one owned stack into either a suggested posting price or a hold. Input: the current lowest unit price (`current`), the robust trend, the cost basis per unit (`basisUnit`), the stack size (`qty`), the player's per-stack profit goal (`goal`, copper), the vendor sell price per unit (`vendorUnit`, may be unknown) and the cut rate in bp. SellThat never posts; the price is shown, not sent.
1. An unknown or zero `current`, an unknown trend, an unknown basis, goal or quantity, or a cut rate of 10000 bp or more (or not a rate) SHALL give no result (`nil` with a reason: `no current price`, `no trend`, `unknown basis`, `unknown goal`, `bad quantity`, `bad rate`). Unknown is never 0.
2. **Hold on a crash.** When `current` is below 85% of the trend (`current × 20 < trend × 17`; exactly 85% is not a crash), the result SHALL be a hold with reason `below 85% of trend` (a crash is more often a dump than a new normal).
3. **Profit floor.** The per-unit net needed is `needUnit = basisUnit + ceil(goal / qty)`. The profit price is the smallest price `p` with `p − ceilCut(p) ≥ needUnit`, which is `ceil(needUnit × 10000 / (10000 − cutBp))`. The floor is the larger of the profit price, `vendorUnit` (when known) and 1 copper.
4. **Price.** Let `cap = resetCap` when optional `resetCap` is a valid positive price strictly above `trend`, otherwise `cap = trend`. The suggested price SHALL be `min(current − 1, cap)`, raised to the floor when it is below it. When the floor is above `cap`, no price at or below `cap` reaches the goal and the result SHALL be a hold with reason `floor above trend`. (Projections in `SellProjection` remain capped by `ExpectedUnit`, never inflated by `resetCap`.)
5. The result SHALL be `{ action = "post", unit, floorUnit, total = unit × qty }` or `{ action = "hold", reason }`. A product of 2^53 or more, or a basis, goal or trend whose intermediate would reach 2^53, SHALL give `nil` with reason `too large`.

#### Scenario: Undercut by one copper
- **WHEN** current is 1000 copper, the trend is 1100, the basis is 300, qty is 1, the goal is 100, there is no vendor price and the cut is 500 bp
- **THEN** the floor is 422 copper and the suggested price is 999 copper

#### Scenario: Never above the trend
- **WHEN** current is 2000 copper and the trend is 1100
- **THEN** the suggested price is 1100 copper

#### Scenario: A crash is held
- **WHEN** the trend is 1000 and current is 849
- **THEN** the result is a hold (`below 85% of trend`); at 850 it posts at 849

#### Scenario: The floor wins
- **WHEN** current is 400, the trend is 450, the basis is 300, qty is 1, the goal is 100 and the cut is 500 bp
- **THEN** the floor is 422 and the suggested price is 422 copper (not 399)

#### Scenario: Floor above the trend
- **WHEN** the floor is 422 and the trend is 421
- **THEN** the result is a hold (`floor above trend`)

### Requirement: Sale speed gate
`Rules.SaleSpeed` SHALL decide whether a flip's item sells steadily enough. Input: `priceDays` (the days with a price in the last 14, from `Rules.PriceDays`), optional `minPriceDays` (default 10; integer from 1 to 14), the item's own auctions in the last 14 days: `ended` (own auctions that sold or expired, counted from mail invoices) and `sold` (units sold in them; `nil` for both means there is no own data), and optional `outsideSoldPerDayMilli` (external market velocity in thousandths sold per day, whole integer below 2^53, or `nil`).
- **Own data.** With `ended ≥ 3` the item has own data, source `own`. Its speed is `soldPerDayMilli = floor(sold × 1000 / 14)` (rounded down, never overstated). The item passes when `soldPerDayMilli ≥ 100` (0.1 sold per day); below that it SHALL be hidden with reason `slow seller`. Fewer than 3 own outcomes are too few to measure, so the item has no own data.
- **Outside data.** When there is no own data and `outsideSoldPerDayMilli` is given, the item has outside data, source `outside`, with `soldPerDayMilli = outsideSoldPerDayMilli`. The item passes when `soldPerDayMilli ≥ 100` (0.1 sold per day); below that it SHALL be hidden with reason `slow seller`. Own data (`ended ≥ 3`) SHALL always take precedence over outside data.
- **No speed data.** When neither own data nor outside data is present, the speed is unknown, a labeled state with no number (`soldPerDayMilli` is `nil`, never 0), source `days`. The item passes when `priceDays ≥ minPriceDays` (default 10); otherwise it SHALL be hidden with reason `few price days`.
- `Rules.PriceDays(obs, today)` SHALL count the distinct days in `[today − 13, today]` with a known price.
- `priceDays` that is not an integer from 0 to 14, `minPriceDays` (when given) that is not an integer from 1 to 14, an own count that is not a whole number with `sold` and `ended` both given, or an `outsideSoldPerDayMilli` (when given) that is not an integer of copper SHALL give `nil` with reason `bad price days`, `bad min price days`, `bad own data` or `bad outside data`.

#### Scenario: Ten of fourteen days
- **WHEN** there is no own data, no outside data, `minPriceDays` is omitted, and the item has a price on 10 of the last 14 days
- **THEN** it passes with unknown speed; with 9 days it is hidden (`few price days`)

#### Scenario: Preset day threshold
- **WHEN** there is no own data, no outside data, `minPriceDays` is 3 (Starter), and the item has a price on 3 of the last 14 days
- **THEN** it passes with unknown speed; with 2 days it is hidden (`few price days`)

#### Scenario: Own speed
- **WHEN** 3 own auctions ended in 14 days and 2 units sold
- **THEN** the speed is 142 milli (0.14 per day) and the item passes; with 1 unit sold it is 71 milli and the item is hidden (`slow seller`)

#### Scenario: Outside market speed
- **WHEN** there is no own data, `priceDays` is 3, and `outsideSoldPerDayMilli` is 150
- **THEN** source is `outside`, speed is 150 milli, and the item passes; when `outsideSoldPerDayMilli` is 99 it is hidden (`slow seller`)

#### Scenario: Own speed overrides outside speed
- **WHEN** 3 own auctions ended in 14 days, 2 units sold, and `outsideSoldPerDayMilli` is 0
- **THEN** source is `own`, speed is 142 milli, and the item passes

### Requirement: Profit per gold at risk
`Rules.ProfitPerRisk` SHALL rank a purchase by `floor(profit × 10000 / (cost + deposit))` bp, where `cost` is the purchase total and `deposit` the deposit a repost would put at risk (0 for the vendor route, which has no deposit). An unknown deposit SHALL give `nil` with reason `unknown deposit` (an unknown risk is never 0); a risk of 0 gives `nil` with reason `no risk`; a sum of 2^53 or more or a margin out of range gives `nil` with reason `too large`. A known score ranks above an unknown one; a higher score ranks first; equal scores are ordered by item ID, lowest first. There is no setting for this.

#### Scenario: Deposit counts as risk
- **WHEN** the profit is 3000 copper, the cost 10000 and the deposit 500
- **THEN** the score is 2857 bp (28.57%), not the 3000 bp the cost alone gives

### Requirement: Expected deposit burn
`Rules.ExpectedDepositBurn(deposit, saleRateBp)` SHALL estimate the expected deposit lost to expired postings before a sale, rounded up: `ceil(deposit × (10000 − saleRateBp) / saleRateBp)`. `deposit` SHALL be an integer of copper; `saleRateBp` SHALL be an integer from 1 to 10000 (a 0 bp sale rate never sells). Invalid inputs SHALL give `nil` with reason `unknown deposit` or `bad sale rate`. A result of 2^53 or more SHALL give `nil` with reason `too large`.

`Rules.PriorSaleRateBp(soldPerDayMilli, listedQty)` SHALL provide a conservative prior posting sell-through rate in bp when personal ended postings are fewer than 3 (`MIN_OWN_ENDED`). When `soldPerDayMilli` is a valid copper integer `≥ 100`, an unknown `listedQty` (nil or not an integer of copper) SHALL return `nil`, because a rate without a count would be a guess, and old outside data must not count for less than no outside data. Otherwise let `effSupply = max(1, listedQty)` and `raw = floor(soldPerDayMilli × 10 / effSupply)`, clamped to `[500, 5000]` bp (5%–50%, never assuming >50% without personal history). When `soldPerDayMilli` is nil or `< 100`, it SHALL return `nil`.

`Rules.BreakEvenSaleRateBp(deposit, profit)` SHALL compute the minimum per-post sale rate in bp needed for `ExpectedDepositBurn(deposit, rateBp) < profit`: `0` when `deposit = 0` and `profit > 0`, `ceil(deposit × 10000 / (deposit + profit))` when `deposit > 0` and `profit > 0`, and `nil` when `deposit` is invalid or `profit ≤ 0`.

#### Scenario: Half sale rate burns one deposit
- **WHEN** the deposit is 100 copper and `saleRateBp` is 5000 (50%)
- **THEN** the expected deposit burn is 100 copper

#### Scenario: Low sale rate burns nine deposits
- **WHEN** the deposit is 100 copper and `saleRateBp` is 1000 (10%)
- **THEN** the expected deposit burn is 900 copper

#### Scenario: Rounding up against the player
- **WHEN** the deposit is 100 copper and `saleRateBp` is 3333
- **THEN** the expected deposit burn is 201 copper

#### Scenario: Unknown listed count
- **WHEN** `soldPerDayMilli` is 1000 and `listedQty` is nil
- **THEN** there is no prior (`nil`), and with `listedQty` 1 it is 5000 bp

### Requirement: Empirical posting sale rate
`Rules.PostingSaleRateBp(soldPosts, ended)` SHALL compute the posting sell-through rate in basis points as `floor(soldPosts × 10000 / ended)` from posting counts (not unit counts), so stacking cannot mask expired postings. `soldPosts` and `ended` SHALL be integers of copper with `soldPosts ≤ ended`; invalid inputs SHALL give `nil` with reason `bad own data`. Fewer than 3 ended postings (`ended < 3`) SHALL give `nil` with reason `few outcomes`. When `soldPosts` is 0 (with `ended ≥ 3`), the rate SHALL be `0`.

#### Scenario: One stack of 20 sells and nine postings expire
- **WHEN** `soldPosts` is 1 and `ended` is 10
- **THEN** `PostingSaleRateBp` is 1000 bp (10%), not 10000 bp

#### Scenario: Zero sold postings
- **WHEN** `soldPosts` is 0 and `ended` is 3
- **THEN** `PostingSaleRateBp` is 0 bp

### Requirement: Realized ledger return on capital
`Rules.LedgerRoC` SHALL compute realized ROI and conservative daily RoC for an item's closed postings from `{ realized, soldBasis, depositBurn, holdSec }`. `soldBasis` SHALL count the acquisition basis of sold postings only (never expired relists), and `depositBurn` SHALL count realized expiry deposit losses separately. `roiBp` SHALL be `Rules.ProfitPerRisk({ profit = realized, cost = soldBasis, deposit = depositBurn })`. When `holdSec` is a whole integer of seconds (optional; nil when acquisition time is unknown), `holdDays` SHALL be `max(1, ceil(max(1, holdSec) / 86400))` and `rocPerDayBp` SHALL be `floor(roiBp / holdDays)` (rounding away from zero for negative ROI). When `holdSec` is nil, `rocPerDayBp` SHALL be nil.

#### Scenario: Sold once after one expiry
- **WHEN** `realized` is 850, `soldBasis` is 1000, `depositBurn` is 50, and `holdSec` is 172800 (2 days)
- **THEN** `roiBp` is 8095 bp and `rocPerDayBp` is 4047 bp per day

#### Scenario: Sub-day hold rounds up to one day
- **WHEN** `realized` is 900, `soldBasis` is 1000, `depositBurn` is 0, and `holdSec` is 14400 (4 hours)
- **THEN** `roiBp` is 9000 bp and `rocPerDayBp` is 9000 bp per day

### Requirement: Velocity-adjusted return on capital per day
`Rules.RoCPerDayBp` SHALL compute `floor(riskBp × min(1000, floor(effSpeed / qty)) / 1000)` bp per day, where `riskBp` comes from `Rules.ProfitPerRisk({ profit, cost, deposit })`, `soldPerDayMilli` is an integer of copper (thousandths sold per day), `qty` is a positive integer, and `effSpeed = Share(soldPerDayMilli, shareBp)` when optional `shareBp` (default `10000`, e.g. `COMPETITION_SHARE_BP = 2500` for external market-wide velocity) is given, else `soldPerDayMilli`. Turnover is capped at 1000 milli (1× per day) so intraday compounding is never overstated. Invalid inputs SHALL give `nil` with reason from `Rules.ProfitPerRisk`, `unknown speed`, `bad rate` or `bad quantity`.

#### Scenario: Half-day turnover halves daily RoC
- **WHEN** `profit` is 3000, `cost` 10000, `deposit` 500 (`riskBp` 2857), `soldPerDayMilli` 500 and `qty` 1
- **THEN** `RoCPerDayBp` is 1428 bp per day

#### Scenario: High velocity caps at 1x per day
- **WHEN** `soldPerDayMilli` is 5000 and `qty` is 1
- **THEN** `RoCPerDayBp` equals `riskBp` (2857 bp per day)

### Requirement: Falling-market regime guard
`Rules.RegimeState(obs, today, trend)` SHALL detect a sustained multi-day price drop from the daily values in `[today − 13, today]`. When at least 3 distinct daily values exist in that window, it SHALL return `"falling"`, `"falling market"` if EITHER:
1. Each of the 3 most recent daily values is strictly below `floor(trend × 8000 / 10000)` (80% of trend); OR
2. The newest 3 daily values form a real 2-step slide: `v[n−1] ≤ floor(v[n−2] × 9500 / 10000)` (at least a 5% drop from day `n−2` to day `n−1`), `v[n] < v[n−1]`, AND `v[n] < floor(trend × 8000 / 10000)` (80% of trend).
Otherwise it SHALL return `"normal"`. An invalid `today` or `trend` SHALL give `nil` with reason `unknown day` or `no trend`.

#### Scenario: Three consecutive depressed days (non-descending)
- **WHEN** `trend` is 10000 and the 3 newest daily values in the window are 7000, 7500 and 7999
- **THEN** `RegimeState` returns `"falling"`, `"falling market"`

#### Scenario: Monotonic 3-day slide ending below 80%
- **WHEN** `trend` is 6999 and the 3 newest daily values are 6900, 6049 and 2848
- **THEN** `RegimeState` returns `"falling"`, `"falling market"`

#### Scenario: Sudden 1-day dip with 1c prior noise stays normal
- **WHEN** `trend` is 10000 and the 3 newest daily values are 10001, 10000 and 6500
- **THEN** `RegimeState` returns `"normal"`

### Requirement: Smart cancel decision
`Rules.ShouldCancel` SHALL decide whether canceling and relisting an active owned auction beats waiting. Input: `{ myUnit, marketUnit, trend, basisUnit, qty, goal, vendorUnit, cutBp, lostDeposit, repostDeposit, priorBurn (optional), cancelsUsed (optional), maxCancels (optional), minUndercutBp (optional), competitorDepth (optional), minDepth (optional) }`.
1. Invalid `myUnit` (`nil` or `≤ 0`), invalid `marketUnit`, or non-copper `lostDeposit`, `repostDeposit`, or `priorBurn` (when given) SHALL give `nil` with reason `unknown my price`, `no current price` or `unknown deposit`.
2. **Not undercut and anti-churn guards.** When `marketUnit ≥ myUnit`, it SHALL return `{ action = "keep", reason = "not undercut" }`. When `maxCancels` and `cancelsUsed` are given and `cancelsUsed ≥ maxCancels`, it SHALL return `{ action = "keep", reason = "cancel limit reached" }`. When `competitorDepth` and `minDepth` are given and `competitorDepth < minDepth`, it SHALL return `{ action = "keep", reason = "thin undercut" }`. When `minUndercutBp` is given and `(myUnit − marketUnit) × 10000 < myUnit × minUndercutBp`, it SHALL return `{ action = "keep", reason = "undercut too small" }`.
3. **Floor and crash guard.** It SHALL evaluate `Rules.SuggestPrice({ current = marketUnit, trend, basisUnit, qty, goal, vendorUnit, cutBp })`. When `SuggestPrice` returns `nil`, it SHALL return `nil` with that reason. When `SuggestPrice` returns `hold`, it SHALL return `{ action = "keep", reason = holdReason }`. When `SuggestPrice` returns `post` with `unit ≥ myUnit`, it SHALL return `{ action = "keep", reason = "already at floor" }`.
4. **Deposit-aware profit check.** Let `depositCost = lostDeposit + repostDeposit + (priorBurn or 0)` and `newProfit = PostingProjection(suggestedTotal, basisUnit, qty, cutBp).profit`. Let `netAfterDeposits = newProfit − depositCost`. When `netAfterDeposits < goal`, it SHALL return `{ action = "keep", reason = "deposit cost too high", suggestedUnit, netAfterDeposits, depositCost }`. Otherwise it SHALL return `{ action = "cancel", suggestedUnit, suggestedTotal, netAfterDeposits, depositCost }`. Any intermediate reaching 2^53 SHALL give `nil` with reason `too large`.

#### Scenario: Profitable undercut cancels
- **WHEN** `myUnit` is 1000, `marketUnit` is 950, `trend` is 1000, `basisUnit` is 300, `qty` is 1, `goal` is 100, `cutBp` is 500, `lostDeposit` is 50 and `repostDeposit` is 50
- **THEN** `ShouldCancel` returns `cancel` with `suggestedUnit` 949, `depositCost` 100 and `netAfterDeposits` 501

#### Scenario: Not undercut stays posted
- **WHEN** `myUnit` is 950 and `marketUnit` is 950
- **THEN** `ShouldCancel` returns `keep` with reason `not undercut`

#### Scenario: Deposit cost wipes out goal
- **WHEN** `myUnit` is 1000, `marketUnit` is 950, `trend` is 1000, `basisUnit` is 300, `qty` is 1, `goal` is 550, `cutBp` is 500, `lostDeposit` is 50 and `repostDeposit` is 50
- **THEN** `netAfterDeposits` is 501 (below goal 550) and `ShouldCancel` returns `keep` with reason `deposit cost too high`

#### Scenario: Crash below 85% stays posted
- **WHEN** `myUnit` is 1000, `marketUnit` is 800 and `trend` is 1000
- **THEN** `ShouldCancel` returns `keep` with reason `below 85% of trend`

### Requirement: Position sizing and concentration cap
`Rules.PositionSize` SHALL compute the maximum units to buy for one flip without over-concentrating capital or exceeding market liquidity. Input: `{ budget, buyUnit, maxShareBp (optional, default 2000 = 20%), soldPerDayMilli (optional), maxDaysSupply (optional, default 2), maxQty (optional) }`.
1. Non-copper `budget`, invalid `buyUnit` (`≤ 0`), or invalid `maxShareBp` (not `1..10000`) SHALL give `nil` with reason `unknown budget`, `unknown buy price` or `bad rate`.
2. **Concentration cap.** The item's copper budget SHALL be `cap = Rules.Share(budget, maxShareBp)` (rounded down), giving `capQty = floor(cap / buyUnit)`.
3. **Liquidity cap.** When `soldPerDayMilli` is given (must be integer copper, else `nil`, `unknown speed`), `maxDaysSupply` (1..30, default 2) caps units to `liqQty = floor(soldPerDayMilli × maxDaysSupply / 1000)` (at least 1 when `soldPerDayMilli ≥ 100`, else 0).
4. The recommended quantity SHALL be `min(capQty, liqQty, maxQty)` (omitting nil bounds). It SHALL return `{ qty, capCopper = cap, cappedBy = "budget"|"liquidity"|"limit" }`.

#### Scenario: 20% single-item concentration cap
- **WHEN** `budget` is 100000 copper, `buyUnit` is 5000 copper and `maxShareBp` is 2000 (20%)
- **THEN** `capCopper` is 20000 and `qty` is 4 (not 20)

#### Scenario: Liquidity cap limits slow items
- **WHEN** `budget` is 100000, `buyUnit` is 1000 (`capQty` 20), `soldPerDayMilli` is 1500 (1.5/day) and `maxDaysSupply` is 2
- **THEN** `qty` is 3 and `cappedBy` is `liquidity`

### Requirement: Cross-faction neutral AH arbitrage
`Rules.NeutralArb` SHALL compute the conservative per-stack profit of buying on one faction AH, transferring through the Neutral AH (15% cut on the transfer price, defaulted to `srcBuyUnit` so snipers cannot buy cheaply), and reselling on the destination faction AH (5% cut). Input: `{ srcBuyUnit, destSellUnit, qty, transferUnit (optional, default srcBuyUnit) }`.
- `neutralCutUnit = ceilCut(transferUnit, 1500)`, `destCutUnit = ceilCut(destSellUnit, 500)`.
- `netUnit = destSellUnit − destCutUnit − neutralCutUnit`.
- `profit = (netUnit − srcBuyUnit) × qty`, `basisTotal = (srcBuyUnit + neutralCutUnit) × qty`, `marginBp = floor(profit × 10000 / basisTotal)`.
- Invalid prices, non-positive `qty`, or intermediate overflow (`≥ 2^53`) SHALL give `nil` with reason `unknown buy price`, `unknown sale price`, `bad quantity` or `too large`.

#### Scenario: Profitable cross-faction spread
- **WHEN** `srcBuyUnit` is 10000, `destSellUnit` is 20000 and `qty` is 1
- **THEN** `neutralCutUnit` is 1500, `destCutUnit` is 1000, `profit` is 7500 and `basisTotal` is 11500

### Requirement: Supply-wall guard
`Rules.SupplyWall` SHALL reject a discounted Buy candidate when too many units are listed on the market (indicating a supply flood or new low price rather than a lone mispricing). Input: `{ listedQty, soldPerDayMilli (optional), maxQty (optional, default 10), maxDays (optional, default 5), requireSupply (optional, bool) }`.
1. When `listedQty` is `nil`: if `requireSupply` is `true`, it SHALL fail closed and return `{ passes = false, reason = "unknown supply" }`; otherwise it SHALL return `{ passes = true }`.
2. Non-positive or non-integer `listedQty`, invalid `soldPerDayMilli` (when given), invalid `maxQty` (not `1..10000`), or invalid `maxDays` (not `1..30`) SHALL give `nil` with reason `bad listed qty`, `unknown speed`, `bad quantity` or `bad days`.
3. **With velocity (`soldPerDayMilli` given).** Let `maxUnits = max(1, floor(soldPerDayMilli × maxDays / 1000))`. When `listedQty > maxUnits`, it SHALL return `{ passes = false, reason = "supply wall", maxUnits }`; else `{ passes = true, maxUnits }`.
4. **Without velocity.** When `listedQty ≥ maxQty` (default 10), it SHALL return `{ passes = false, reason = "supply wall", maxUnits = maxQty − 1 }`; else `{ passes = true, maxUnits = maxQty − 1 }`.

#### Scenario: Single mispriced item passes
- **WHEN** `listedQty` is 1 and `soldPerDayMilli` is unknown
- **THEN** `SupplyWall` returns `passes = true`

#### Scenario: Heavy supply wall blocked
- **WHEN** `listedQty` is 16 and `soldPerDayMilli` is unknown (default `maxQty` 10)
- **THEN** `SupplyWall` returns `passes = false` with reason `supply wall`

#### Scenario: High-velocity commodity passes
- **WHEN** `listedQty` is 16 and `soldPerDayMilli` is 10000 (10/day, `maxDays` 5 -> `maxUnits` 50)
- **THEN** `SupplyWall` returns `passes = true`

### Requirement: Recent prior floor
`Rules.RecentPriorLow(obs, today, lookback)` SHALL return the lowest daily value strictly before `today` in `[today − lookback + 1, today − 1]` (default `lookback = 7`, integer `2..30`), or `nil` when no prior day exists in that window. Invalid `today` or `lookback` SHALL give `nil` with reason `unknown day` or `bad days`. A market-route flip SHALL NOT qualify (reason `above recent low`) when `RecentPriorLow` is known and today's buy price is at or above that prior floor.

#### Scenario: Market already listed lower four days ago
- **WHEN** `today` is 20797 and days 20792–20796 contain 2000, 2000, 8050, 6900, 6049
- **THEN** `RecentPriorLow` returns 2000 copper, so a buy at 2848 copper fails with `above recent low`

### Requirement: Order-book buy guard
`Rules.OrderBookBuy` SHALL evaluate an active order-book summary `{ buyUnit, trend, vwap15, depth20 (optional), bait (optional), soldPerDayMilli (optional), maxDepth (optional, default 10), maxDays (optional, default 5) }` for a market-route Buy.
1. Invalid `buyUnit`, `trend`, or `vwap15` (`nil` or `≤ 0`) SHALL give `nil` with reason `unknown buy price`, `no trend`, or `no order book`. Non-copper `depth20` SHALL give `nil` with reason `bad quantity`.
2. **Conservative sell cap.** `sellCap = min(trend, vwap15)`, so projected resale never exceeds the active order book's lowest-15% average price.
3. **Bait snipe and order-book wall.** `bait = (a.bait == true)` flags an isolated 1–2 unit mispricing below `vwap15`, but SHALL NOT bypass the `depth20` supply-wall check. Whenever `depth20` is positive, it SHALL evaluate `Rules.SupplyWall({ listedQty = depth20, soldPerDayMilli, maxQty = maxDepth, maxDays })`; if that fails, it SHALL return `{ passes = false, sellCap, bait, reason = "order book wall", maxUnits }`; otherwise `{ passes = true, sellCap, bait }`.

#### Scenario: Active order book caps optimistic trend
- **WHEN** `buyUnit` is 3000, `trend` is 10000, `vwap15` is 6000, `depth20` is 3, and `bait` is false
- **THEN** `OrderBookBuy` returns `passes = true` with `sellCap` 6000 (not 10000)

#### Scenario: Thick cheap wall blocked
- **WHEN** `buyUnit` is 3000, `trend` is 10000, `vwap15` is 6000, `depth20` is 25, `soldPerDayMilli` is unknown, and `bait` is false
- **THEN** `OrderBookBuy` returns `passes = false` with reason `order book wall`

#### Scenario: Bait listing still respects order-book wall
- **WHEN** `buyUnit` is 1000, `trend` is 10000, `vwap15` is 9500, `depth20` is 50, `soldPerDayMilli` is unknown, and `bait` is true
- **THEN** `OrderBookBuy` returns `passes = false` with `sellCap` 9500, `bait = true`, and reason `order book wall`

### Requirement: Rising-trend momentum buy
`Rules.RisingTrend(obs, today, args)` SHALL detect items in a smooth, demand-backed multi-day uptrend (momentum route `"rising"`). `args`: `{ soldPerDayMilli, listedQty, minGainBp (optional, default 1500), maxDaysSupply (optional, default 3), minMarginBp (optional, default 1000), cutBp (optional, default 500) }`.
1. Invalid `today` (`unknown day`), missing/invalid `soldPerDayMilli` (`unknown speed`), missing/invalid `listedQty` (`unknown supply`), invalid `cutBp` (`≥ 10000`, `bad rate`), or invalid `minMarginBp` (`bad rate`) SHALL return `nil` with that reason.
2. **History and freshness.** From daily values in `[today − 13, today]`, any daily value of 9×10^10 copper or more SHALL return `nil` with reason `too large`. It SHALL require at least 7 distinct days (`RISING_MIN_DAYS = 7`) and the newest day equal to `today`. Split into `early = v[1..n−3]` and `recent = v[n−2..n]`, with `earlyMed = Median(early)`, `recentMed = Median(recent)`, and `cur = v[n]`.
3. **Sustained climb without manipulation.** It SHALL pass ONLY when:
   - `gainBp = MarginBp(recentMed − earlyMed, earlyMed) ≥ minGainBp` (default 1500 = +15%);
   - All 3 newest days are strictly above `earlyMed`;
   - `cur ≥ floor(recentMed × 9500 / 10000)` (not already reversing);
   - No single-day jump in the last 7 days exceeds `2×` the prior day (`v[i] ≤ 2 × v[i−1]`), and `cur × 10 ≤ earlyMed × 25` (`cur ≤ 2.5× earlyMed`);
   - `soldPerDayMilli ≥ 1000` (1+ sale/day) AND `listedQty ≤ max(1, floor(soldPerDayMilli × maxDaysSupply / 1000))` (tight supply, default ≤ 3 days).
4. **Observed exit cap.** Never invent an exit price above every observed price in the window. Let `maxObs` be the highest daily value in `vals` (and capped by optional positive `maxTargetUnit`, such as `vwap15`, when given). Let `need = cur + ceil(cur × minMarginBp / 10000)`; if `need × 10000 ≥ 2^53` it SHALL return `nil` with reason `too large`; otherwise `reqTarget = ceil(need × 10000 / (10000 − cutBp))`. If `maxObs < reqTarget`, it SHALL return `{ passes = false, reason = "no observed upside" }`. Otherwise return `{ passes = true, buyUnit = cur, targetUnit = reqTarget, earlyMed, recentMed, gainBp, maxSupply }`. Otherwise `{ passes = false, reason }`.

#### Scenario: Steady liquid uptrend with observed headroom passes
- **WHEN** 7 daily values are 1000, 1050, 1100, 1150, 1300, 1800, 1500 (`today`), `soldPerDayMilli` is 5000, `listedQty` is 10, `minMarginBp` is 1000, and `cutBp` is 500
- **THEN** `RisingTrend` returns `passes = true` with `buyUnit = 1500` and `targetUnit = 1737` (bounded by observed high 1800)

#### Scenario: Uptrend with no observed headroom rejected
- **WHEN** 7 daily values are 1000, 1050, 1100, 1150, 1300, 1450, 1500 (`today`), `soldPerDayMilli` is 5000, `listedQty` is 10, `minMarginBp` is 1000, and `cutBp` is 500
- **THEN** required target 1737 exceeds observed high 1500, so `RisingTrend` returns `passes = false` with reason `no observed upside`

#### Scenario: Single-day buyout spike rejected
- **WHEN** the last day jumps from 1000 to 2500 (`> 2×`)
- **THEN** `RisingTrend` returns `passes = false` with reason `price spike`

#### Scenario: Oversupplied rising item rejected
- **WHEN** `soldPerDayMilli` is 1000 and `listedQty` is 10 (exceeds 3-day tight-supply cap of 3)
- **THEN** `RisingTrend` returns `passes = false` with reason `supply wall`

### Requirement: Market reset projection
`Rules.ResetProjection(listings, opts)` SHALL evaluate the conservative cost, break-even volume, and risk of buying all listings strictly below an effective target price and relisting at that target. `opts`: `{ targetUnit, house (optional), trendUnit (optional), wallPrice (optional) }`.
1. Missing tables (`no args`) or invalid `targetUnit` (`unknown target price`) SHALL return `nil` with that reason. `effectiveTarget` SHALL be `min(targetUnit, trendUnit, wallPrice)` over all positive valid copper bounds provided.
2. Let `cutBp, worstCaseHouse = CutRateBp(opts.house)` and `netUnit = effectiveTarget − CutCeil(effectiveTarget, cutBp)`. If `netUnit ≤ 0`, return `nil`, `no net price`.
3. Across all valid positive `{ price, qty }` entries in `listings`: entries with `price < effectiveTarget` accumulate `unitsToBuy` and `resetCost = Σ(price × qty)`; entries with `price ≥ effectiveTarget` accumulate `competitorWallUnits` and distinct price tiers `competitorWallTiers`. Any product or intermediate sum reaching 2^53 SHALL return `nil`, `too large`. When `unitsToBuy = 0`, return `nil`, `nothing below target`.
4. `breakEvenUnits = UnitCeil(resetCost, netUnit)`, `grossNet = Mul(netUnit, unitsToBuy)` (`nil`, `too large` on overflow), and `projectedProfit = grossNet − resetCost`.
5. `risk` SHALL be `"high"` when `breakEvenUnits > Share(unitsToBuy, 8000)` OR `competitorWallTiers ≥ 5` OR `competitorWallUnits − unitsToBuy ≥ unitsToBuy`; else `"medium"` when `breakEvenUnits > Share(unitsToBuy, 6000)` OR `competitorWallTiers ≥ 2`; else `"low"`. The result SHALL carry `{ effectiveTarget, unitsToBuy, resetCost, netUnit, cutBp, worstCaseHouse, breakEvenUnits, projectedProfit, competitorWallTiers, competitorWallUnits, risk }`.

#### Scenario: Exact reset cost and ceiling break-even
- **WHEN** `listings` are `(500, 10), (700, 10), (1000, 5)`, `targetUnit` is 1000, `trendUnit` is 1200, and `house` is `"faction"`
- **THEN** `effectiveTarget` is 1000, `unitsToBuy` is 20, `resetCost` is 12000, `netUnit` is 950, `breakEvenUnits` is 13, `projectedProfit` is 7000, and `risk` is `"medium"`

### Requirement: Flip projection
For an item seen in a scan: `buyUnit` is the current price and SHALL be from today (age 0); `sellUnit` is the trend price; `profit = (sellUnit − ceilCut(sellUnit) − buyUnit) × qty`; `basisTotal = buyUnit × qty`. A flip SHALL NOT be projected when the trend is unknown or provisional.

#### Scenario: Missing resale target
- **WHEN** the trend is unknown
- **THEN** the flip has no projection

### Requirement: Margin and qualification
Margin SHALL be `floor(profit × 10000 / basisTotal)` bp, computed exactly. It SHALL be unknown (not infinite, not 0) when basisTotal is 0, and unknown when its magnitude is 2^53 or more. A projection SHALL qualify as a **high-profit opportunity** when `profit ≥ minProfit` (default 10000 copper) AND (`basisTotal = 0` OR `profit × 10000 ≥ minMarginBp × basisTotal`), compared exactly in integers. No intermediate value SHALL reach 2^53: a valid profit and basis SHALL NOT get an unknown margin, or fail to qualify, only because `profit × 10000` or `minMarginBp × basisTotal` is 2^53 or more. `minMarginBp` defaults to 3000 (30%), is player-set from 0 to 100000, and the player MAY raise either threshold.

#### Scenario: Exactly 30%
- **WHEN** basisTotal is 10000 and profit is 3000 with minProfit 0
- **THEN** the projection qualifies (equality qualifies)

#### Scenario: Just under
- **WHEN** basisTotal is 10000 and profit is 2999 with minProfit 0
- **THEN** the projection does not qualify

#### Scenario: Large amounts
- **WHEN** profit and basisTotal are both 10^12 copper and minMarginBp is 3000
- **THEN** the margin is 10000 bp and the projection qualifies

#### Scenario: Margin out of range
- **WHEN** profit is 2^52 copper and basisTotal is 5000 copper
- **THEN** the margin (2^53 bp) is unknown

### Requirement: Vendor flip qualification
A vendor-route flip has an instant, risk-free exit with no auction house cut, deposit, or buyer wait. A vendor-route projection SHALL qualify when `profit > 0` AND `profit ≥ vendorMinProfit`, where `vendorMinProfit` defaults to `1` copper (any positive profit) and MAY be any valid copper integer (`0 ≤ vendorMinProfit < 2^53`). Margin percentage (`minMarginBp`) SHALL NOT gate a vendor-route flip. When the projection or `profit` is missing or not a valid signed integer, it SHALL fail with reason `no projection`; when `vendorMinProfit` is not a valid copper integer, it SHALL fail with reason `bad thresholds`; when `profit ≤ 0`, it SHALL fail with reason `no profit`; when `profit < vendorMinProfit`, it SHALL fail with reason `below minimum profit`.

#### Scenario: Small instant vendor gain qualifies without margin gate
- **WHEN** profit is 1 copper on a 15000 copper purchase with default vendorMinProfit (1)
- **THEN** the vendor flip qualifies

#### Scenario: Below custom vendor minimum profit
- **WHEN** profit is 99 copper with custom vendorMinProfit (100)
- **THEN** the vendor flip does not qualify with reason `below minimum profit`

#### Scenario: Zero profit never qualifies
- **WHEN** profit is 0 copper with vendorMinProfit 0
- **THEN** the vendor flip does not qualify with reason `no profit`

### Requirement: Realized results
A sale SHALL be realized from the mail invoice: `realizedNet = bid − consignment` exactly as the invoice gives them, `realizedProfit = realizedNet − basisUnit × qty`, with the basis recorded when the auction was posted. `basisUnit × qty` SHALL follow "Copper multiplication"; when it is unknown, or the realized profit is not an integer above −2^53 and below 2^53, the realized sale SHALL be unknown with reason `too large`. An expired or cancelled auction SHALL realize `−deposit` (the deposit is lost). Each invoice SHALL be counted exactly once, at the moment its money is taken, and a repeated event for the same mail SHALL change nothing.

#### Scenario: Invoice
- **WHEN** an invoice reports bid 16000 and consignment 800 for a posting with basis 155 copper per item, quantity 1
- **THEN** realizedNet is 15200 and realizedProfit is 15045

#### Scenario: Basis total too large
- **WHEN** an invoice reports bid 0 and consignment 0 for a posting with basis 2^52 copper per item, quantity 4
- **THEN** the realized sale is unknown with reason `too large`

### Requirement: Posting projection
When the player posts an auction, the buyout is known exactly, so its projection SHALL be computed on the stack total: `projected = buyoutTotal − ceilCut(buyoutTotal) − basisUnit × qty`. `basisUnit × qty` SHALL follow "Copper multiplication"; when it is unknown, or the projected profit is not an integer above −2^53 and below 2^53, the projection SHALL be unknown with reason `too large`. A posting without a buyout SHALL use the minimum bid in place of the buyout and SHALL carry `bidOnly = true`.

#### Scenario: Posting a stack
- **WHEN** the player posts 20 items for a buyout of 1g 01c (10001 copper) at a faction house with a basis of 5 copper each
- **THEN** the cut is 501 copper and the projected profit is 9400 copper

#### Scenario: Basis total too large
- **WHEN** the player posts 4 items for a buyout of 1 copper with a basis of 2^52 copper each
- **THEN** the projection is unknown with reason `too large`

### Requirement: Projected versus realized
Every posting SHALL store its projected profit at the time it was posted. The game's invoice names the item (not its ID) and gives bid and buyout, so a sale SHALL be matched to the oldest open posting with the same item name and buyout, and the same quantity when the invoice gives one. The report SHALL show projected and realized totals over the same set of matched postings only; an unmatched sale SHALL be shown separately and never mixed into the comparison.

#### Scenario: Identical postings
- **WHEN** two open postings match the same invoice
- **THEN** the oldest matching posting receives the sale

### Requirement: Gold history
SellThat SHALL record each character's money at login, on money change (at most once per 60 seconds) and at logout, and SHALL keep the last value of each day as that day's close. A realm total SHALL list the characters it includes; a character with no record SHALL be missing, never 0.

#### Scenario: Daily close
- **WHEN** two observations for a character fall on one day
- **THEN** the later value is the close

### Requirement: Scan reminder
SellThat SHALL remember the time of the last full Auctionator scan. When the auction house opens and the last full scan is older than `remindHours` (default 4) or unknown, SellThat SHALL remind the player once per visit, and every report SHALL show the age of its data.

With reminders enabled and Auctionator active, each report SHALL use one 28-unit row when due, with direct start at the auction house and passive text elsewhere.

#### Scenario: Unknown scan time
- **WHEN** the auction house opens without a known scan time
- **THEN** the player receives one reminder for that visit

#### Scenario: Start and follow a full scan
- **WHEN** the player clicks Run full scan in the SellThat tab
- **THEN** Auctionator starts once without changing tabs, and its progress updates the row
- **AND** only confirmed full scan completion records the exact event time and shows green confirmation for five seconds

#### Scenario: Scan unavailable or interrupted
- **WHEN** Auctionator cannot scan or reports failure
- **THEN** SellThat keeps the previous scan time and shows recovery guidance without claiming success

#### Scenario: Standalone navigation
- **WHEN** the player opens the standalone report with overdue or missing data
- **THEN** the reminder requires no interaction and all pages remain accessible

#### Scenario: Fresh scan
- **WHEN** the scan is current and confirmation has expired
- **THEN** the report reserves no space for the reminder

#### Scenario: Sell bar disabled
- **WHEN** the Auction House opens with Auctionator active, a reminder due and selling controls hidden
- **THEN** SellThat SHALL show the dismissible reminder alone outside its report tab

#### Scenario: Reminder interval upgrade
- **WHEN** a profile first upgrades from the 24-hour default
- **THEN** SellThat SHALL change 24 hours to four once and preserve other intervals

### Requirement: Display rounding
Realized and ledger amounts SHALL be shown exactly. Projected amounts SHALL be shown rounded down to the silver, so a projection never reads higher than its value.

#### Scenario: Fractional silver
- **WHEN** a projection is 199 copper
- **THEN** the report shows one silver

### Requirement: Current price before a purchase
For an owned item with a recorded purchase, the purchase day SHALL be the day of its newest purchase lot. A current price whose day is not newer than the purchase day (same day or earlier) SHALL be ignored: the expected unit SHALL be the trend alone, not provisional, and SHALL carry `currentIgnored = true`. When the trend is unknown, the expected price SHALL be unknown with reason `no price since purchase` and `currentIgnored = true`. A current price from a later day SHALL be used as usual.

#### Scenario: Bought today, priced today
- **WHEN** the player bought the item on day 100, the current price is 300 copper from day 100 and the trend is 1000 copper
- **THEN** the expected unit is 1000 copper with `currentIgnored = true`

#### Scenario: Bought today, no trend
- **WHEN** the player bought the item on day 100, the current price is from day 100 and the trend is unknown
- **THEN** the expected price is unknown with reason `no price since purchase`

#### Scenario: A newer price
- **WHEN** the player bought the item on day 100, the current price is 300 copper from day 101 and the trend is 1000 copper
- **THEN** the expected unit is 300 copper and `currentIgnored` is false

### Requirement: Copper multiplication
A unit amount times a count SHALL be `unit × qty`, where both are integers of copper (0 or more, below 2^53). A product of 2^53 or more SHALL be unknown with reason `too large`; an input that is not such an integer SHALL make the product unknown, never 0.

#### Scenario: Stack total
- **WHEN** a unit of 10000 copper is multiplied by 5
- **THEN** the product is 50000 copper

#### Scenario: Overflow
- **WHEN** a unit of 2^52 copper is multiplied by 2
- **THEN** the product is unknown with reason `too large`

### Requirement: Unit cost of a purchase
The unit cost of a purchase SHALL be `ceil(total / qty)`, so a recorded cost is never below what was paid. The total SHALL be an integer of copper and qty an integer of 1 or more; otherwise the unit cost SHALL be unknown.

#### Scenario: Rounding up
- **WHEN** 3 items cost 10 copper in all
- **THEN** the unit cost is 4 copper

#### Scenario: No items
- **WHEN** the quantity is 0
- **THEN** the unit cost is unknown

### Requirement: Share of an amount
A share of an amount SHALL be `floor(copper × bp / 10000)`, so a budget is never overstated. The rate SHALL be a finite integer of any size; a rate below 0 SHALL count as 0 and a rate above 10000 as 10000. An amount that is not an integer of copper, or a rate that is not a finite integer, SHALL make the share unknown.

A fixed budget in copper SHALL never exceed the gold carried: the budget is the lower of the two when the gold is known. When the gold is unknown the fixed amount stands and the budget line SHALL say that the gold is unknown. The cap uses the share at 10000 bp; it adds no other rule.

#### Scenario: Fixed budget above the gold carried
- **WHEN** the fixed budget is 5000 copper and the gold carried is 3000 copper
- **THEN** the budget is 3000 copper

#### Scenario: Rounding down
- **WHEN** the amount is 999 copper and the rate is 1000 bp
- **THEN** the share is 99 copper

#### Scenario: Rate above all of it
- **WHEN** the amount is 1000000 copper and the rate is 20000 bp
- **THEN** the share is 1000000 copper

#### Scenario: Very large rates
- **WHEN** the amount is 100 copper and the rate is 2^53 bp, or −2^53 bp
- **THEN** the share is 100 copper, or 0 copper

### Requirement: Active trading earnings
Rules.TradingHourly SHALL return floor(realized copper × 3600 / active seconds) on signed integer net results with positive integer seconds. Invalid input or absolute scaled result at least 2^53 before division SHALL return nil with a reason. Count matched recommendation sales and confirmed lost deposits by finish day. Count each finished posting once.

#### Scenario: Negative earnings round down
- **WHEN** a loss of one copper takes 7200 active seconds
- **THEN** the hourly return is minus one copper

### Requirement: Observed strategy rates
Rules.ObservedRateBp SHALL return floor(10000 × count / total) for whole counts between zero and a positive total. Invalid or absent totals return nil with a reason. Use wins over fully sold recommendations with known results and sold units over acquired units. These descriptive rates never set the forecast.

#### Scenario: One of three
- **WHEN** one of three units sells
- **THEN** sell-through is 3333 basis points

### Requirement: Executable trade estimates
A market pick SHALL deduct estimated deposit burn once from gross flip profit for its final quantity and compute margin on that net profit. Its chart SHALL use the market route price limit. Position sizing SHALL use personal daily volume when available or floor external volume at 25% of reported thousandths per day before applying the two-day cap.

#### Scenario: Reduced purchase
- **WHEN** a five-unit opportunity becomes a one-unit pick at 70000 copper with a 100000 target, 5% cut and 2000 burn
- **THEN** profit is 23000 copper and margin is 3285 basis points

#### Scenario: External demand
- **WHEN** market volume is ten units a day and no personal rate is available
- **THEN** the two-day cap is five units

### Requirement: Trading budgets and performance
Speculative purchases SHALL use at most 10% of the scan budget rounded down, limited to funds left after recommended purchases. The existing concentration and quantity caps apply within that amount. The daily return score SHALL use the lower of the forecast and measured daily return when at least three finished resale postings have complete results and a measured holding period. No historical score SHALL increase a projection.

#### Scenario: Conservative ranking
- **WHEN** forecast daily return is 1500 basis points and measured daily return is 300
- **THEN** the ranking uses 300 basis points

#### Scenario: Strategy totals
- **WHEN** completed postings have both projected and realized values
- **THEN** the report sums these values by recorded purchase strategy and shows missing or mixed strategies separately. Held cost uses remaining lot quantity times purchase unit cost, including reserved units once. The seven-day card shows matched flip results only and marks missing data as unknown.

### Requirement: Single vendor purchase
Buy to Vendor SHALL use the largest single purchase at the quoted lowest price within the remaining purse and 20 units. Use one whole auction or a divisible commodity tier. Skip known lots that do not fit. Unknown stock permits a one-item estimate. Use the same quantity for costs, profit, search and shopping lists. Show unit and purchase profit for quantities above one using the existing fee-free projection.

#### Scenario: Separate purchases
- **WHEN** twenty fixed auctions each offer one item with a profit of 100 copper
- **THEN** recommend one item and count 100 copper once

#### Scenario: Single stack or divisible commodity
- **WHEN** one stack of 20 or a commodity tier of 80 units is available with 100 copper profit per unit and enough gold
- **THEN** recommend 20 and display 1s / 20s

#### Scenario: Budget limits fixed auctions
- **WHEN** the cheapest fixed lots contain 7, 12 and 20 items and only 10 units are affordable
- **THEN** plan the lot of 7

### Requirement: Manual bag queries
Manual Quick Scan SHALL first query the purchases listed on the open Buy page. It SHALL then query each distinct unbound bag item the client can search, then the remaining priority items. Each complete result SHALL show in the lists before the scan ends.

#### Scenario: More than 30 items
- **WHEN** the player starts Quick Scan with 31 distinct searchable bag items and one is pinned
- **THEN** the queue includes all 31 once and leaves the last full scan time unchanged

#### Scenario: Quick Scan from Buy to Vendor
- **WHEN** the player starts Quick Scan on Buy to Vendor with two listed deals
- **THEN** SellThat checks the two deals before the bags

### Requirement: Sustained Junk market
SellThat SHALL use at most one complete exact search per item, market and UTC day. Replace same-day observations. Exclude partial and owner-contaminated results. Use the last 14 days including today. Each observation counts once, even with no listings. Never interpret total quantity or a minimum quote as multiple listings. A day may hold any number of listings. A malformed day (not a list of price and quantity pairs) SHALL be skipped and SHALL NOT count as observed. Invalid settings give no signal.

A market hold SHALL also need a qualifying day aged 0 to 7 days. It SHALL end when the newest day with enough listings and units has a median that, after the rounded-up cut, nets under vendor.

#### Scenario: Consistent supply
- **WHEN** at least five days and at least 60% of observed days support the same profitable price range
- **THEN** hold the item. Compute each day's median unit ask across buyout listings, including each listing once. Use the median of daily medians with at least three listings and five units as the center. Count only days whose median and at least three listings totaling at least five units are within 30% of the center. Require each counted day's median after rounded-up fees to beat vendor by at least 20% and 500 copper per unit. Use player-configured limits and the existing receipt advantage.

#### Scenario: Old market
- **WHEN** the newest qualifying day is 8 days old
- **THEN** there is no market hold, and at 7 days old there is

#### Scenario: Price fell below vendor
- **WHEN** the newest day with enough listings nets under vendor
- **THEN** there is no market hold

#### Scenario: Busy and malformed days
- **WHEN** a day holds more than 200 listings, or one day is malformed
- **THEN** the long day counts and the malformed day is ignored

#### Scenario: Isolated asks
- **WHEN** no verified receipt demand and no sustained market exists
- **THEN** ordinary eligible Junk needs no minimum auction history. One seller offering a single large stack does not prove sustained activity.

#### Scenario: Appearance sales
- **WHEN** a gray weapon or armor stack is eligible and the client confirms its appearance is collected, or that there is no appearance to collect
- **THEN** allow the gear through the Junk queue when its signal is thin or favors the vendor, subject to all other protections
- **AND** a price below 85% of trend still pauses auction posting but cannot by itself block this merchant sale
- **AND** hold gear with verified receipt demand or a sustained profitable auction market
- **AND** white gear needs the separate white gear option, which is off by default

#### Scenario: Explicit non-equipment
- **WHEN** the client reports `INVTYPE_NON_EQUIP_IGNORE` for an item outside the weapon and armor classes
- **THEN** treat its location as empty for Junk classification and skip the appearance lookup
- **AND** retain the quality, opt-in, quest, protection and market checks

#### Scenario: Missing clearance
- **WHEN** a quest, protection, item or required market lookup fails or remains unresolved
- **THEN** block the sale and repeat the checks before each request, including after confirmation
- **AND** an unresolved appearance holds white gear for manual review, and marks a gray gear sale as judged

### Requirement: Sold market difference
SellThat SHALL show actual stack proceeds minus estimated auction proceeds after the rounded-up cut per unit, with an explicit sign. Use only the sale-time market. For Junk require a qualifying daily median today and enough consistent price days. For other tradable items use a same-day quote backed by at least three price days. Omit unknown comparisons from the sum.

#### Scenario: Partial coverage
- **WHEN** a stack pays 200 copper and two units would each net 95 copper on the AH, and another stack has no quote
- **THEN** show +10 copper for that stack and total, and a dash for the unknown stack

### Requirement: No auction value proof
`Rules.NoAuctionValue(sources, today, vendorUnit, cutBp)` SHALL be the only proof that auctions pay no more for an item than a merchant. `sources` holds one list of `{ day, copper }` observations per price source, or `false` for a source that failed. A quote counts when its age (`today − day`) is 0 to 7 days. A price is under vendor when `price − CutCeil(price, cutBp) ≤ vendorUnit`. A `nil` `cutBp` (unknown auction house) SHALL use the 5% faction cut for this test only, because a higher cut would overstate the case for vendoring. The daily price is the highest counted quote of any source on that day.

The counted quotes SHALL cover at least two different days, because one listing on one day does not prove that an item is worthless. The result SHALL be `true` when the newest counted quote of every source that has one is under vendor, and the median of the daily prices is under vendor. It SHALL be `false` when a quote disproves either test. It SHALL be `nil` with a reason when a source failed (`source failed`), no quote counts (`no quote`), all counted quotes are from one day (`one price day`), or `today`, `vendorUnit`, `cutBp` or an observation is invalid (`unknown input`).

#### Scenario: Quote age
- **WHEN** quotes under vendor are 7 and 6 days old
- **THEN** the result is true, and with the older one 8 days old it is nil (`one price day`)

#### Scenario: One price day
- **WHEN** every counted quote, from one source or more, is from one day
- **THEN** the result is nil (`one price day`)

#### Scenario: Net equal to vendor
- **WHEN** vendor is 95 copper, the cut is 5% and the quotes on two days are 100 copper
- **THEN** the result is true, and with a vendor price of 94 copper it is false

#### Scenario: Old spike and new lowball
- **WHEN** six days are under vendor and one absurd quote four days ago is not the newest of its source
- **THEN** the result is true
- **WHEN** only today's quote is under vendor and earlier days are above it
- **THEN** the result is false

#### Scenario: Second source
- **WHEN** one source's newest quote is under vendor and another source's newest quote is above it
- **THEN** the result is false

### Requirement: Supply count applies with Companion data
SellThat SHALL pass `requireSupply` to the Buy evaluation only while the loaded Companion data for this market is current: its export day is at most `maxAgeDays` days before today. Stale, absent or disabled data SHALL NOT enforce it, exactly as without a Companion. A Companion listed count SHALL be unknown when the export day or the item's own newest price day is more than `maxAgeDays` days before today. A row shown without a count SHALL keep the Low confidence cap, the one-unit batch and the unknown stock wording. The stored setting SHALL NOT change. When the requirement hides items and no purchase is shown, the Buy page SHALL tell the player to browse the Auction House, and on WoW Forever also to run SellThat Companion.

#### Scenario: Companion data with a missing count
- **WHEN** Companion data is current, the option is on and an item has no listed count
- **THEN** Buy does not offer the item

#### Scenario: No Companion data
- **WHEN** no Companion data is loaded
- **THEN** the item is judged without the supply count requirement

#### Scenario: Old Companion data
- **WHEN** the export day is `maxAgeDays + 1` days before today
- **THEN** the item is judged without the supply count requirement and no supply note appears

#### Scenario: Old item in a new export
- **WHEN** the export is from today and the item's newest price day is more than `maxAgeDays` days old
- **THEN** the listed count is unknown

### Requirement: Clear auction value
`Rules.ClearAuctionValue(sources, today, vendorUnit, cutBp, settings)` SHALL decide whether auctions clearly pay more for one unit than a merchant. It SHALL use the sources, the 0 to 7 day window and the daily price of "No auction value proof". The newest quote is the lowest of the sources' newest counted quotes, so one source's odd listing is not enough when another source disagrees. A price clears vendor when, after the rounded-up cut, it beats the vendor unit price by at least `greyAdvantage` copper and at least `junkMargin` percent. A `nil` `cutBp` (unknown auction house) SHALL use the 15% neutral cut, because this test must not overstate the auction.

The result SHALL be `true` when the newest quote and the median of the daily prices both clear vendor, and `false` otherwise. It SHALL be `nil` with a reason when a source failed (`source failed`), no quote counts (`no quote`), or an input is invalid (`unknown input`). One price day is enough, because a hold never loses the item.

#### Scenario: Valuable white item
- **WHEN** vendor is 25 copper, the quote today is 20 gold, `greyAdvantage` is 500 and `junkMargin` is 20
- **THEN** the result is true

#### Scenario: Cheap listing above vendor
- **WHEN** vendor is 22 copper and the quote is 43 copper
- **THEN** the result is false

#### Scenario: Sources disagree
- **WHEN** one source's newest quote is 20 gold and another source's newest quote is 26 copper, with vendor 25 copper
- **THEN** the result is false

### Requirement: Bait listing
`Rules.SkipBait(rows, current)` SHALL return the next price and the bait units when the cheapest listing of one complete direct search is a bait: its price equals `current`, at most 2 units in total have that price, and the next price is at least 25% higher (`next × 4 ≥ current × 5`). `rows` is a flat list of unit price and units, in any order. Without a next price, or with an invalid or missing value, the result SHALL be `nil`.

#### Scenario: One cheap unit
- **WHEN** one unit is listed at 200 copper, 18 units at 1450 and the trend is 1400
- **THEN** the next price is 1450 with 1 bait unit, and the suggested price is 1400 copper

#### Scenario: Real supply
- **WHEN** three units are listed at 200 copper and 18 units at 1450
- **THEN** there is no bait

#### Scenario: Small step
- **WHEN** one unit is listed at 1000 copper and the next price is 1249
- **THEN** there is no bait; at 1250 there is

#### Scenario: Price moved
- **WHEN** the cheapest listed price is 200 copper and the current price is 300
- **THEN** there is no bait

### Requirement: Use of a bait
A Sell row with a bait SHALL use the next price as its current price for the projection and the suggestion, both still capped by the trend, and SHALL show both prices. Only a search of today SHALL count. SellThat SHALL check the latest search again before it stages the stack.

#### Scenario: Supply since the search
- **WHEN** a later search finds ten units at the price that was a bait
- **THEN** SellThat does not stage the stack at the old suggestion

#### Scenario: Older search
- **WHEN** the search is from yesterday
- **THEN** there is no bait and the lowest price counts

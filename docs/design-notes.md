# p05-shopping-flips: "buy low, sell high, loop closed"

## Approach
Flips are the centre. After a scan SellThat (1) turns the scan into a **flip plan inside a per-scan budget**, (2) writes it as the replace-on-export Auctionator list **"SellThat: Flips"** (`CreateShoppingList` + `ConvertToSearchString` with `quantity`), (3) **records each purchase** the player makes (the price paid becomes `purchaseUnit`, so `Rules.Basis` returns it), (4) **surfaces the bought items as sell opportunities** (first section of Report 1, a chat line, tooltip, mask) when they reach the bags, and (5) follows the round trip **buy -> post -> sell** into Report 2 as *flip realized profit* (`Ledger:Summary().flip`). Bag sell opportunities, Report 1/2, AH panel, `/st`, reminder, tooltip, mask and CheckThat are all present.

## How the loop is closed (no protected action is automated)
- **Plan:** `Engine.Opportunities` -> `Flips.Plan(rows, budget)`: best profit first; a row too big for what is left is cut to `IDiv(left, buyUnit)` units and re-projected with `Rules.FlipProjection`, kept only if it still qualifies. Unknown gold = no budget = no flips. The player clicks Buy in Auctionator; the list quantity caps what the search wants.
- **Budget:** `budgetBp` (default 1000 = 10% of gold carried) or an explicit `budgetCopper`. Set with `/st set budgetpercent 10`, `/st set budgetcopper 50g`.
- **Purchase:** the buyer invoice (`GetInboxInvoiceInfo` "buyer") read when the player takes the item (`TakeInboxItem`/`AutoLootMailItem` hooks) -> a lot `{itemID, qty, unit, flip}`. Unit cost is rounded **up**. `/st bought <item> <count> <total>` records one by hand. A lot is tagged `flip` when the item was on a plan written by SellThat.
- **Post:** hooks on `StartAuction`/`PostAuction` (Era) and `C_AuctionHouse.PostItem`/`PostCommodity` (Forever) watch the player's own post: one ledger posting per stack, lots consumed oldest first, basis = the lot's unit price (highest unit among lots: never understates cost).
- **Sale:** seller invoice at `TakeInboxMoney`; an in-flight guard makes a doubled take count once. Expired/cancelled mail (matched by the game's own subject strings) loses the deposit.

## Money rules
All money goes through `ns.Rules`. Where the brief needed a calculation Rules has no function for, a helper in `Model/Flips.lua` builds it from Rules calls only. **Proposed rules** (so these can move into Rules.lua, spec and oracle):
1. `Rules.FractionFloor(copper, bp)` = `floor(copper x bp / 10000)`. Now: `copper - CutCeil(copper, 10000 - bp)` (exact identity, rounds down: a budget is never overstated). Used by `Flips.Budget`.
2. `Rules.Mul(unit, qty)` = `unit x qty` with overflow check. Now: `FlipProjection{..., cutBp = 0}.basisTotal`. Used for commodity stack totals (unit price x quantity), for gold-to-copper parsing of settings, and for the lots' cost.
3. `Rules.UnitCeil(total, qty)` = `ceil(total / qty)`. Now: `-IDiv(-total, qty)`. Used to turn a purchase total into a per-unit cost that is never below what was paid.
Sums (`spent`, `left`, ledger totals) only add or subtract values Rules returned.

**Rule tension to decide:** a bag item uses `min(current, trend)` (spec: expected sale price) while a flip uses the trend. Right after buying a flip at today's low price, the bought stack's *sell* projection is therefore low (or negative) until the next Auctionator price update shows what is left on the market. Report 2 is exact (projection from the real buyout, realized from the invoice); the bought-flips row is deliberately conservative. Not changed: Rules is read-only here.

## Guardrails beyond the rules
Every row says its data age; a stale or missing price has no number and a sentence for the reason ("Show hidden"); provisional (no trend) and worst-case-15% badges; flips need a price from today **and** a trend of at least `minPoints` days (SellThat records its own daily observations, so flips appear after about 3 days of use); "no budget" suggests nothing; projected amounts round down, realized are exact; unmatched sales and postings without a basis/deposit are shown apart and left out of the totals.

## Measured vs assumed
Measured: everything under `luajit tests/run.lua` (6 files) and `ct test` (50 tests, both fake clients). Not measured in a real client: all rows below.

## Unverified assumptions (each is guarded, with a fallback)
1. `Auctionator.Database.db` keys are item IDs (**unofficial**; used only to list the items a scan knows). Fallback: the items SellThat already tracks plus the bags, so a fresh install finds no flips until it has seen items (a bag item, `/st bought`).
2. `Auctionator.API.v1.RegisterForDBUpdate(caller, fn)` exists (UNCONFIRMED). Fallback: sweep on AH open; scan time is then day-only and the reminder treats "scanned today" as fresh only for `remindHours >= 24`.
3. `GetInboxInvoiceInfo` returns `"buyer"` with `bid` = total paid, and the invoice is still readable inside the `TakeInboxItem` hook. `GetInboxItem` returns `(name, itemID, texture, count)` (as in the fake client).
4. Era `GetAuctionSellItemInfo` returns the item ID as 10th value; `StartAuction` prices are per stack; run time 1/2/3 means 2/8/24 hours.
5. `UnitFactionGroup("npc")` at the AH says Alliance/Horde (faction house) or Neutral; unknown stays worst case 15%.
6. "Sell" stages the item with `UseContainerItem` on the player's click (needs the AH open); Auctionator's own selling tab pick-up is not called (it is not in `API.v1`). The scan reminder's button clicks a tab whose text matches "scan" (unofficial). `KeepThat.Classify` is a guess; absent = no effect.
7. Auctionator's price/age give no listing count: a flip's quantity is the `flipQty` setting (default 1), not the real depth.

## Known gaps
Vendor price: Auctionator's vendor cache (`GetVendorPriceByItemID`) holds merchant buy prices, not vendor sell prices; SellThat does not use it. (A Black Market merchant sells Bauxite for 20g, which projected 70,000% margins.)

No Auctionator history seed (the trend takes `minPoints` days to build); settings are slash-only (`/st set`); the bought-lot basis covers the whole bag stack of an item; a lot is not reduced when items are vendored or used (pruned after 30 days). UX is left to the Codex pass.

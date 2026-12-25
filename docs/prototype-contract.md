# SellThat — Prototype contract

> Historical. The prototypes and `tools/score.py` are not in this repository.

Ten prototypes explore different answers to the same brief. They share the money rules and this contract, so they can be scored on equal terms by `tools/score.py`. Each prototype lives in `prototypes/pNN-<slug>/` and is a complete, loadable addon.

## The brief (from the author)

- Use Auctionator price trends to find **high-profit items in your bags** and **in Auctionator full-scan results** (items to buy and resell).
- **Report 1 — Opportunities:** items with profit ≥ 30% after auction house fees (or the player's own higher or lower threshold), and a minimum profit in gold.
- **Report 2 — Results:** historical gold amounts, and realized against projected profit from auctions posted and sold.
- Both reports appear **inside the auction house window** (a tab or panel) with **streamlined selling through Auctionator**, and as a **standalone window** that opens anywhere (`/st`).
- **Guardrails** keep every money number accurate, above all projected profit (`openspec/specs/profit-rules/spec.md`).
- **Remind the player to scan** when the data is old.
- **Tooltip line and bag item mask** that mark opportunities, like KeepThat's; KeepThat may be integrated.
- **Goal:** earn as much gold as possible, as easily as possible, without market analysis by the player.
- **Integrates with CheckThat.** UX is designed later in Codex.

## Required layout

```
prototypes/pNN-<slug>/
  DESIGN-NOTES.md          approach, why, trade-offs, what is measured vs assumed, known gaps (≤ 2 pages)
  SellThat/
    SellThat_Vanilla.toc   ## Interface: 11509, ## Version: 0.0.NN, ## SavedVariables: SellThatDB
    SellThat_Camelot.toc   ## Interface: 16001, same files in the same order
    Locales/enUS.lua       every player-facing sentence as L["The whole English sentence"]
    Core/Adapter*.lua      the only files that call game functions (guarded, pcall, nil when missing)
    Model/Rules.lua        byte-identical copy of shared/Model/Rules.lua
    Model/Engine.lua       pure Lua (see "Scoring contract")
    Model/Ledger.lua       pure Lua (see "Scoring contract")
    Integrations/Auctionator.lua
    Integrations/CheckThat.lua   every CheckThat call, guarded
    Integrations/KeepThat.lua    optional; detect and degrade
    UI/...                 AH panel, standalone report, tooltip line, bag mask, scan reminder
  tests/test_*.lua         unit tests; run with `luajit tests/run.lua` from the prototype folder
  tests/ct/test_*.lua      `ct test` whole-addon tests in CheckThat's fake client
  plans/sellthat.yaml      CheckThat plan: version step first, no-Lua-error step last, auto steps preferred
```

Ace3 libraries may be copied from `../wow-keepthat/KeepThat/Libs` with `embeds.xml`; credit them in `THIRD_PARTY.md`.

## Scoring contract

`tests/acceptance/test_contract.lua` loads only `Model/Rules.lua`, `Model/Engine.lua` and `Model/Ledger.lua`, so these three must be pure Lua with no game globals.

`ns.Engine.Opportunities(snapshot, settings) → rows`

```lua
snapshot = {
  today = <day number>, house = "faction" | "neutral" | nil,
  bags   = { { itemID =, qty =, vendorUnit = (nil if unknown), purchaseUnit = (optional),
               purchaseDay = (optional: day of the newest purchase lot) }, ... },
  prices = { [itemID] = { { day =, copper = }, ... } },   -- daily observations
  scan   = { [itemID] = { available = n } },               -- seen in the last full scan: flip candidates
  vendor = { [itemID] = vendorUnit },                       -- vendor prices for scan items
  rows = { row, ... },                                      -- optional: rows already built (the sweep's flips), merged and sorted
}
settings = { minProfit =, minMarginBp =, maxAgeDays =, windowDays =, minPoints = }
row = { itemID =, kind = "sell" | "flip", qty =, profit = (nil when unknown), marginBp =,
        qualifies = bool, provisional = bool, worstCaseHouse = bool, reason = string | nil,
        currentIgnored = bool (sell rows: the current price is not newer than the purchase day, so only the trend is used) }
```

A flip's quantity is `scan[itemID].available`, or 1 when absent.

`ns.Ledger.New(store) → ledger` (`store` is a plain table the addon keeps in saved variables)

```lua
ledger:Post{ itemID, itemName, qty, buyout, basisUnit, deposit, house, time } → postingId
ledger:Sale{ mailKey, itemName, bid, buyout, consignment, qty = (optional), time } → postingId | nil
ledger:Expire(postingId)
ledger:Summary() → { matched, projected, realized, open, unmatched = { count, net } }
```

## Scorecard (`python3 tools/score.py`)

| Gate (must pass) | Check |
| --- | --- |
| Rules | `Model/Rules.lua` is byte-identical to `shared/Model/Rules.lua` |
| Money stays in Rules | no `* 0.05`, `/ 10000`, `0.15`, `1500` or `500` money arithmetic outside `Rules.lua` (static scan) |
| Contract | `tests/acceptance/test_contract.lua` passes |
| Loads | `ct test` passes on both clients |
| Plan | `ct validate` and `ct lines --strict` pass on `plans/sellthat.yaml` |
| TOCs | both TOCs list the same files in the same order; every listed file exists |
| Saved size | `tests/size` passes: 30 days of prices for 8,000 items stay under 2 MB |
| Performance | `tests/perf` passes in `ct test` on both clients: a full scan of 8,000 items (2,000 not cached) sweeps in chunks of at most 400, asks item data only for bag and plan items, refreshes nothing on item-data events for other items, and ends in at most 2 full refreshes |

| Scored | Weight |
| --- | --- |
| Own unit tests pass, and their number | 10 |
| Feature coverage: the brief's 9 features present and wired (reviewed) | 30 |
| Ease: steps from opening the AH to posting an opportunity (reviewed) | 20 |
| Guardrails beyond the rules: provenance shown, stale data hidden, reasons shown (reviewed) | 20 |
| Client and integration robustness: both AH APIs, Auctionator missing, CheckThat missing | 10 |
| Simplicity: lines of code per feature, no dead code | 10 |

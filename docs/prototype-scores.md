# SellThat — Prototype scores and decision

> Historical. The prototypes and `tools/score.py` are not in this repository.

Ten prototypes were built in parallel on 2026-12-07 against `docs/prototype-contract.md`. All of them share `shared/Model/Rules.lua` without changes.

## Gates (deterministic, `tools/score.py`)

The gates check: Rules identical, money only in Rules, TOCs, contract test, `ct test` on both clients, and plan validate + lines --strict.

| Prototype | Gates | ct tests | Unit checks | Holdout (unseen) | Addon LOC |
| --- | --- | --- | --- | --- | --- |
| p01 baseline | all pass | 50/50 | 323 | 19/19 | 1865 |
| p02 Auctionator history | all pass | 31/31 | 2144 | 19/19 | 1850 |
| p03 ledger-first | all pass | 52/52 | 1429 | 19/19 | 2545 |
| p04 sell queue | all pass | 43/43 | 234 | 19/19 | 2103 |
| **p05 shopping-list flips** | **all pass** | **50/50** | **1404** | **19/19** | **2079** |
| p06 confidence | all pass | 38/38 | 2245 | 19/19 | 1907 |
| p07 KeepThat-aware | all pass | 58/58 | 336 | 19/19 | 2263 |
| p08 event-sourced | all pass | 34/34 | 563 | **18/19** | 2121 |
| p09 native AH tab | all pass | 55/55 | 436 | 19/19 | 2345 |
| p10 lean (no Ace) | all pass | 52/52 | 152 | 19/19 | 1455 |

The holdout (`tests/acceptance/test_holdout.lua`) was written after the builds and none of the builders saw it. It found one real defect: in p08, a posting with an unknown house type does not get the worst-case 15% cut.

## Reviewed scores (out of 100)

These scores are judgment, from the code, the DESIGN-NOTES, a capability inventory and the builders' reports. No prototype has run in the real game yet.

| Prototype | Tests 10 | Features 30 | Ease 20 | Guardrails 20 | Robustness 10 | Simplicity 10 | **Total** |
| --- | --- | --- | --- | --- | --- | --- | --- |
| p05 shopping-list flips | 9 | 27 | 15 | 16 | 7 | 7 | **81** |
| p06 confidence | 9 | 23 | 14 | 18 | 9 | 8 | **81** |
| p03 ledger-first | 10 | 26 | 12 | 19 | 7 | 5 | 79 |
| p04 sell queue | 6 | 23 | 19 | 15 | 7 | 7 | 77 |
| p07 KeepThat-aware | 7 | 25 | 14 | 16 | 9 | 6 | 77 |
| p01 baseline | 7 | 23 | 13 | 16 | 7 | 8 | 74 |
| p09 native AH tab | 8 | 24 | 17 | 13 | 5 | 6 | 73 |
| p02 Auctionator history | 9 | 23 | 12 | 14 | 6 | 8 | 72 |
| p10 lean | 5 | 22 | 12 | 15 | 7 | 10 | 71 |
| p08 event-sourced | 7 | 23 | 13 | 15 | 6 | 6 | 70 |

## Decision: p05 is the base

p05 ties p06 on points. The tie goes to p05 because it fits the goal best ("earn as much gold as possible, as easily as possible"). It is the only prototype that closes the whole money loop:

1. A scan becomes a budgeted buy plan (a per-scan cap, default 10% of gold).
2. The plan goes to Auctionator as the replace-on-export shopping list `SellThat: Flips`, through the official API.
3. Buyer invoices record the real purchase price as the cost basis.
4. Bought items come back as sell opportunities.
5. Report 2 tracks buy → post → sell profit.

The other prototypes either value flips at the vendor price (and overstate their profit) or leave purchases unrecorded.

## Grafts to bring into the base, in order

| From | What | Why |
| --- | --- | --- |
| p04 | The sell-queue bar: the best item and a "Sell next" button, shown with no clicks when the AH opens | Lowest effort: 2 clicks to the first post |
| p06 | `Model/Confidence.lua` (High/Medium/Low with reasons; Low hidden) | The player can trust the list without analysis |
| p03 | Deposit from the money drop at post time; `/st audit` replay; gold bar chart | Report 2 accuracy and proof |
| p09 | Real SellThat tab on both AH frames, with one report widget for the tab and `/st` | AH integration from the brief |
| p07 | Settings window (AceConfig, as in KeepThat), house auto-detect, mask placement that coexists with KeepThat | Settings are slash-only today |
| p02 | Seed trends from Auctionator's own history | Trends on day one, but only after the probe below confirms the fields |

## Before more code: one CheckThat probe

Every prototype depends on the same game behavior that nobody has measured. One probe plan, run once on each client, settles it:

- `Auctionator.API.v1.RegisterForDBUpdate` exists and fires after a full scan.
- The shape of `Auctionator.Database.db` (and `GetPriceHistory`) for the scan item list and the history seed.
- The Auctionator selling hand-off: EventBus `BagItemClicked` or `UseContainerItem` with the Selling tab open.
- The `GetInboxInvoiceInfo` result order (and whether it has a count), for buyer and seller invoices.
- What AH duration choices 1, 2 and 3 mean on each client.
- `UnitFactionGroup("npc")` / `GetAuctionHouseDepositRate()` at a faction and at a neutral auctioneer.
- The deposit from the client functions against a money drop.

## Open decisions for the author

1. **Basis for just-bought flips.** p05 found a conflict in the rules. A bought stack is valued at `min(current, trend)`, and right after a cheap buy, "current" is the price that was just paid. So the stack reads as a loss until the next scan. Proposed rule: ignore a current price older than the purchase.
2. **New Rules helpers.** p05 builds three helpers from Rules calls: integer multiply, unit cost rounded up, and the budget share. Proposed: add `Rules.Mul`, `Rules.UnitCeil` and `Rules.Share` to the spec and the oracle.
3. **KeepThat API.** KeepThat has no public way to read its marks. The proposal (p07): `KeepThat.API.v1.GetItemMark(callerID, itemID) → "endgame" | "leveling" | "both" | nil`.
4. **Flip quantity.** Auctionator's API does not give how many items are listed. Today a flip is quantity 1 (a setting), so few flips reach the 1g minimum.

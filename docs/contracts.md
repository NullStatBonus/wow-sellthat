# SellThat — External Contracts & Probe Log

Every external API SellThat calls (other addons, game APIs that differ across clients, and outside data) is documented here. Unofficial APIs are guarded in `pcall` inside their own module under `SellThat/Integrations/` or `SellThat/Core/Adapter*.lua`, with a documented fallback.

## 1. Auctionator (`SellThat/Integrations/Auctionator.lua`)

All calls pass `callerID = "SellThat"` inside `pcall`. Any error disables the Auctionator integration for the session and records the reason in `ns.Log`.

### Official `Auctionator.API.v1`
| Function | Used for | Notes |
| --- | --- | --- |
| `GetAuctionPriceByItemID(caller, itemID)` | Current unit market price (copper) | Filtered through `Rules.Price` |
| `GetAuctionAgeByItemID(caller, itemID)` | Days since last scan (0 = today; nil past 21) | Non-negative integer check |
| `CreateShoppingList(caller, name, searches)` | Export `"SellThat: Flips"` or `"SellThat: Pick"` | Guarded |
| `ConvertToSearchString(caller, opts)` | Exact item search string with quantity | Guarded |
| `MultiSearchExact(caller, { name })` | One-click Buy search on Shopping tab | Optional; falls back to `CreateShoppingList` + AH tab click |
| `RegisterForDBUpdate(caller, fn)` | Full pass after a scan, only when the events below are missing. It also fires after every shopping search, so it cannot prove a full scan | Callback observed on Forever 16001. Fallback: sweep on `AUCTION_HOUSE_SHOW` |

> **Do NOT call `GetVendorPriceByItemID`.** Auctionator's vendor cache stores the price a *merchant charges* (buy price), not what a vendor pays. Calling it caused false 70,000% vendor-flip projections (e.g., Bauxite at 20g). Vendor sell prices come only from the client's `GetItemInfo` via `Core/Adapter.lua`.

### Unofficial Auctionator internals (guarded, with fallback)
| Internal | Used for | Fallback when absent/changed |
| --- | --- | --- |
| `Auctionator.Database.db` | Enumerate scanned item IDs in `UniverseIter()` (capped at `UNIVERSE_MAX = 8000`, chunked per frame) | Sweep checks `OutsideData`, saved `ns.db.prices`, and bag items only (`Tracked items only`) |
| `Auctionator.State.FullScanFrameRef:CanInitiate()` and `:InitiateScan()` | The SellThat tab uses Auctionator’s own button path on a click. It respects cooldown and active scans. | On missing controls, direct the player to Auctionator. Never send a separate query. |
| `Auctionator.EventBus:Register` with `FullScan.Events` | `ScanStart`, fractional `ScanProgress`, `ScanFailed` and `ScanComplete`. Only completion shows 100% and confirms the time even for unchanged prices. | Without these events use manual scanning. Keep DB-update and opening sweeps. Without DB updates, completion requests a sweep. |
| `Auctionator.IncrementalScan.Events` (Forever) and `Auctionator.Search.Events.PricesProcessed` (Era) | Tell a shopping search from a full browse scan. A search updates only its own items. | Without these events the public callback starts a full pass. |
| Auction house tab click (`A.ClickAHTab("[Ss]can")` / `"[Ss]hopping"`) | Sell bar’s "Open scan tab" button and legacy Buy fallback | Prints plain instruction to open the Auctionator tab manually |
| `AuctionatorSellingFrame.SaleItemFrame.Price:SetAmount(unitCopper)` | Auto-fill suggested unit price when Auctionator's Selling tab is open | Logs fallback and defers to Blizzard's `A.SetSellPrice` (never disables official `API.v1`) |

Offline check with Auctionator 359 on both clients used its scan frame, event bus and DB callback registration. Stubbed game calls received one request per click. Live scan delivery remains unverified. The minimum fresh item count still controls scan days for confidence.

The [optional browser replay](design-integration.md#replay-installed-auctionator) supplies normalized lots to the installed Auctionator's `Database:ProcessScan` and fires `PricesProcessed` on its event bus. These two test inputs stay in `tests/market/`. SellThat uses its regular DB callback and API reads. Count unique item IDs in the resulting database. Auctionator 360 can count a batch boundary twice in its completion callback.

## 2. Outside Price Data (`SellThat/Integrations/OutsideData.lua`)

- Reads the optional static Lua table written by `companion/` into `SellThat_Data/OutsidePrices.lua` or the legacy `SellThat/Data/OutsidePrices.lua` at login or `/reload`. The import leaves `SavedVariables` intact.
- Live Auctionator observations **always win** on any overlapping day; outside data fills missing historical days and supplies today's fresh price only when Auctionator has no price for today.
- Required attribution: `CreditLine()` and `ItemCredits(itemID)` surface source credits (e.g., `"Data by Example (https://example.invalid)"`) in Settings → About and item details.

## 3. Optional Integrations

- **KeepThat** (`SellThat/Integrations/KeepThat.lua`) is optional. For a loaded KeepThat, merchant sales require an explicit `false` from `KeepThat_ShouldKeep(itemID)`. A `true` answer protects the item. A missing function, disabled integration, error, or unknown answer locks the item. The legacy classifier alone cannot authorize a merchant sale. See [KeepThat #59](https://github.com/NullStatBonus/wow-keepthat/issues/59).
- **Other addons** (`SellThat/Integrations/OtherAddons.lua`) can hold an item through the `keep-item` question of LibThatThat (`AskAll`). SellThat asks for the list, once for each item ID, and asks again right before each merchant sale and before it stages an auction stack. It holds the item when any answer has `keep = true`, when an addon fails and when the question cannot be asked. No answer does not hold it. KeepThat is left out: its direct check above is the only word on it. SellThat shows the addon title and reason as plain text of at most 80 characters.
- **LibThatThat** minor 21 supplies SellThat’s addon-owned presentation. [Package evidence and boundaries](library-verification.md#libthatthat-17) cover the report, settings, merchant companion, Log and official game anchors. SellThat owns saved state, quotes and actions. A missing or failed confirmation cancels the pending batch.
- **Item class** comes from `GetItemInfoInstant`. Its fourth result can be `INVTYPE_NON_EQUIP_IGNORE` for ordinary Junk. Treat this value like an empty equip location. A missing location remains unknown. Weapons, armor and items with wearable slots still require appearance checks. Ammo (class 6) has the slot `INVTYPE_AMMO`, so the supply check by class comes first: 5 reagent, 6 projectile, 7 trade goods, 9 recipe, 19 profession, weapon subclass 16 (thrown) and Miscellaneous subclass 1 (reagent). Both client files list these classes. The class of each live item is not measured.
- **Appearance, tools and equipment sets (live answers unmeasured).** `C_TransmogCollection.GetItemInfo`, `AccountCanCollectSource`, `PlayerHasTransmogItemModifiedAppearance`, `C_Item.GetItemSpell` or `GetItemSpell`, and `C_EquipmentSet.GetEquipmentSetIDs` / `GetItemIDs` are read guarded. The function set exists on both clients. Their answers for gray weapons, gray armor, a collectible white item, a tool and a saved set are **not measured** on Classic Era or Forever. SellThat reads an empty `GetItemInfo` answer as "no appearance" only when the item data is cached, and `AccountCanCollectSource` returning data loaded and not collectible as the same. A failed call is unknown. A spell lookup on uncached data is unknown. A client without `C_EquipmentSet` has no sets; a failing set call holds the stack. To probe, open a merchant with the listed items and read the `merchant visit` counts in the support summary.
- **Merchant** uses the bag slot and the client item sell price. Profitable requires a same-day Auctionator or fallback Companion quote. Verified Junk demand uses matched auction posting IDs in this market, with same-character fallback for older postings without a market key. Count each receipt once on its UTC collection day. Compare actual proceeds after consignment to current vendor value for the full quantity. Listings and estimates never count as receipts. A separate signal uses the latest complete direct AH result per UTC day in the current market. Store alternating unit buyouts and quantities in `junkDepth[day][itemID]` for up to 30 days. Skip partial and own-auction results. Auctionator minimum prices and aggregate Companion supply cannot establish listing counts. Check bag quest flags, quest IDs, quest class and available localized quest starter text. Weapons, armor and clothing require an appearance answer (next item). Thin price history is eligible. The 85% posting rule alone cannot lock a Junk stack at a merchant. Verified demand or a current sustained profitable price blocks automatic sales. A failed source blocks auto-sale. The controller rechecks every stack before requesting a sale. It requires the expected gold increase, empty slot and exact bag count decrease before it credits the visit and continues. The action shortcut uses the same dispatcher. Chat reports confirmed SellThat sales. Sold also reconciles direct bag losses with buyback entries and the exact gold change. In the absence of a buyback row, the current vendor price must explain the remaining gain. Sales outside SellThat are labeled Player. The signed auction comparison uses sale-time evidence and excludes unknowns from the total. Closing the merchant cancels remaining requests and clears the ledger.
- **Auction value of white items.** White Miscellaneous junk and white gear use three sources: the Auctionator quote with its age, saved daily prices and the exact Companion market. A clear value holds the stack, and a failed source holds it too.
- **Companion listed counts.** The export takes `q` from the item's newest price day, however old. SellThat reads `q` only when both the export day (`generatedAt`) and the last day in `p` are within **Maximum price age in days**. **Require market supply count** applies only while the export day is within that limit.
- **CheckThat** (`SellThat/Integrations/CheckThat.lua`) uses `ActiveRun("SellThat")` to identify the plan by title. **SellThat foundation plan** pauses the trading button, automatic exports and trade sampling. **SellThat live probes** keeps normal play settings and records event times. SellThat works without CheckThat.

### Classic Era verification (11509)

SellThat 0.22.3 passed all ten foundation checks on Classic Era, including tab registration, the background price sweep, Quick Scan and the saved-data audit (plan `47d0234a`, revision 27). The sweep ran when the auction house opened. Delivery of `RegisterForDBUpdate` after a full scan remains unverified.

The separate live probe run (plan `92e74937`, revision 13) passed the version, Settings and error checks. The six background checks were pending at collection. Both mail steps were skipped. Further live checks on both clients are deferred under old issue 4 and old issue 5.

## 4. Auction House Posting API (`SellThat/Core/Adapter_AH.lua`)

Code paths are chosen by feature detection (checking whether the function exists), never by client name.

| Client | Functions hooked | Buyout semantics | Status |
| --- | --- | --- | --- |
| Classic Era (11509) | `StartAuction`, `PostAuction` (legacy) | Stack total (`buyout`), `stackSize`, `numStacks` | Verified in the fake client. The foundation run checked the hooks only. A live posting remains unverified. |
| WoW Forever (16001) | `C_AuctionHouse.PostCommodity` | Per-unit (`unitPrice * quantity`) | Verified |
| WoW Forever (16001) | `C_AuctionHouse.PostItem` | Per-item (`qty = 1, stacks = quantity`, multisell) per Blizzard `Blizzard_AuctionHouseItemSellFrame` | Verified in Blizzard UI source; confirm live seller invoice in-game |

### Transaction evidence

- Classic Era uses the visible `AuctionFrameAuctions` pane and `AuctionsItemButton` from Blizzard_AuctionUI. Forever uses `AuctionHouseFrame:SetPostItem`. Both paths check the sell slot after placement. The addon never uses a bag item to stage it.
- Overlapping post requests share the first successful event channel. A second channel cannot confirm the next queued request. Check mixed posting sequences in game.
- Both clients' Blizzard MailFrame.lua read `canReply` at position 12 and `isGM` at 13 in `GetInboxHeaderInfo`. Position 14 holds the first item quantity. Check the trust flags on genuine returned auctions in game.
- Count matching outstanding invoices before and after collection. Require fewer outstanding copies and either a smaller inbox or a newly cleared attachment or payment. A failed take or timeout gives no credit.
- Vendor accounting retains the original bag and money snapshot for up to two seconds when only one change is visible. Verify the exact payout in either event order. Closing the merchant ends the observation.

## 5. `PLAYER_MONEY` Timing Probe (`openspec/specs/gold-sources/spec.md`)

For a merchant loss, a successful `InRepairMode()` call with nil or false
means idle. A return of 1 or true means active. A missing API, a failed
call or another value leaves the cursor unknown. CheckThat models 1 and
nil. Native return types still need confirmation on both clients.

`WINDOW` (10 s), `QUEST_WINDOW` (1 s) and `LOOT_WINDOW` (250 ms) in `SellThat/Core/Money.lua` are currently **PROVISIONAL** until measured on both clients.

| Event pair | Classic Era (11509) | WoW Forever (16001) | Notes |
| --- | --- | --- | --- |
| Merchant sell/buy vs `PLAYER_MONEY` | _pending probe_ | Window open for sale and buyback | Confirm `MERCHANT_SHOW` is still open when `PLAYER_MONEY` fires |
| Repair action vs `PLAYER_MONEY` | _pending probe_ | 122 ms after repair | Measure delta from `RepairAllItems` to `PLAYER_MONEY` |
| Loot coin vs `PLAYER_MONEY` | _pending probe_ | Gains 114 and 144 ms after close | Confirm money-loot notification order |
| Mail invoice (`TakeInboxMoney`) vs `PLAYER_MONEY` | _pending probe_ | 234 ms and 206 ms after invoice read | Confirm invoice readable before money event |
| `QUEST_TURNED_IN` vs `PLAYER_MONEY` | _pending probe_ | Gains 453 and 61 ms after turn-in | Both credited to quests |

Forever merchant, repair and mail observations come from SellThat 0.22.2, run `SellThat-1797090948-a923`, revision 39, plan `db68d0a4`. Both collected invoices were unmatched. They establish timing only. The two-item posting was skipped.

Forever run `SellThat-1797093490-4ec0`, revision 23, plan `abcb253e`, supplied the quest and loot timings. Both gains after duplicate closes went to Other. That build did not log `CHAT_MSG_MONEY`. The two delays support a short provisional window. The client event order still needs live confirmation.

**Delayed loot.** Both clients label `CHAT_MSG_MONEY` as Money Loot. SellThat records the event time during a probe and ignores the chat text. The first `LOOT_CLOSED` starts the 250 ms window, even if auto-loot skipped `LOOT_OPENED`. A second close does not extend it.

The first balance change after close must be a gain with no competing source. Both the gain and `CHAT_MSG_MONEY` must arrive inside the window, in either order. If the gain arrives first, SellThat can move that receipt from **Other (unknown)** to **Loot** on the original day. The receipt count and gold balance stay the same. Without confirmation, an unexplained gain stays under **Other (unknown)**.

During **SellThat live probes**, the last 200 SellThat debug lines can include `[probe] <event> <seconds> [details]`. Use the attempt evidence from CheckThat. Compare timestamps only within the same client session. The clock is `GetTime` in seconds, printed to three decimal places. Missing clock data gives no measurement.

- Compare each changed balance (`PLAYER_MONEY gain` or `loss`) with the surrounding merchant, loot and mail open/close events. Subtract the time of `repair`, `quest` or `invoice` from the money event time. Keep negative delays and timeouts for review. A card pass confirms observations. Keep the windows provisional until both clients have measurements.
- `scan ... callback` records delivery from Auctionator. `scan ... fallback` confirms the opening sweep completed without a registered callback. Record these outcomes separately. A registered callback with no delivery remains unverified.
- On Forever, `PostItem ... 2 <buyout> <id1>,<id2>` records two confirmed postings. The first `sale ... <buyout> <id> <invoiceCount>` must match the captured price and oldest ID. Compare gross buyout in copper with the displayed per-item price. The invoice count can be nil. Use the invoice price before fees and deposit refunds.

## 6. Live Single-Item AH Queries (`SellThat/Core/Adapter_AH.lua`)

Used by **Quick Scan** (`ST-009`, Top-30 Hot Watchlist) and live availability verification. Code paths are chosen by function presence, never by client name, and never execute automatic purchases.

| Client | Readiness check | Query call | Result event(s) | Normalization |
| --- | --- | --- | --- | --- |
| WoW Forever (16001) | `C_AuctionHouse.IsThrottledMessageSystemReady()` | `C_AuctionHouse.SendSearchQuery(itemKey, {}, false)` | `ITEM_SEARCH_RESULTS_UPDATED`, `COMMODITY_SEARCH_RESULTS_UPDATED` | Per-unit price & summed tier quantity directly from search results |
| Classic Era (11509) | `CanSendAuctionQuery()` | `QueryAuctionItems(itemName, nil, nil, 0, false, nil, false, true)` | `AUCTION_ITEM_LIST_UPDATE` | Stack buyout normalized to unit price via `Rules.UnitCeil(buyout, qty)` |

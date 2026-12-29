# SellThat UX design

> Historical prototype rationale. For current behavior use the [shared report layout](ux-layout.md), [user guide](user-guide.md) and [integration guide](design-integration.md).

Open the auction house to see the best stack to sell. Open **SellThat** to compare the rest. After collecting auction mail, open **Finance** to see what the flips earned. The sell bar comes from p04, the two report hosts from p09, the confidence explanation from p06, and the settings window and bag mark from p07. Keep p05's budgeted shopping list and purchase-cost tracking. [UX brief](ux-brief.md) · [Prototype decisions](prototype-scores.md) · [Shared presentation contract v1](../../wow-keepthat/DESIGN.md)

## Where the player works

Append one **SellThat** tab at the trailing end of the auction house's top-level tab strip, after the installed Blizzard and Auctionator tabs. Players who already use Selling or Shopping keep their familiar tab order and their selected tab on entry. The tab opens **Opportunities** on first use. **Finance** is its sibling inside the report. **Settings** opens a separate settings window and returns to the same report on close.

Use one extra action on the auction house frame, **Sell next**. It brings the best eligible bag stack to Selling without a visit to the report. Put it in a short SellThat-owned bar below the host and its tabs. Place it above the host if the lower edge would leave the screen. Keep Blizzard's price, search, confirmation and Post controls clear. Show the compact scan reminder in the same reserved space. Omit an Auctionator-frame button, minimap icon and LDB launcher. They add entry points without shortening either the sale or the review.

Both hosts mount the same report widget with the same rows, chart, filters, detail selection and scroll anchor. Host adapters supply bounds, visibility and auction-house availability. Only one report is visible at a time. Selecting the AH tab transfers focus from the standalone report. Explicit `/st` opens or toggles the standalone report, restoring the previous AH tab if needed. Closing the AH hides its tab content and bar. An open standalone report immediately becomes read-only for market actions. Inspection, filtering and settings work anywhere.

### Classic Era · AuctionFrame

```text
+ Auction House -------------------------------------- X +
| [Sell] [Buy to resell] [Finance]            [Settings] |
| Auctionator full scan today       Faction house, 5% cut |
| Meets your profit goals                                |
| Item and quantity         Projected profit    Margin   |
| [icon] Silk Cloth x20          1g 80s          90.0%   |
|        High   Auctionator today                 [Sell] |
| Waiting for price days (3)                             |
| ...                                             [Buy]  |
| Selected item: unit prices, trend, dates, source     v |
+--------------------------------------------------------+
 [Browse] [Bids] [Auctions] [Auctionator tabs...] [SellThat]
 [Silk Cloth x20   Projected 1g 80s   High     Sell next]
```

Shown with SellThat selected. On arrival the host's existing page occupies the body and the same bar is visible. Use p09's named `AuctionFrameTab<n>`, the installed legacy tab template (e.g. `AuctionTabTemplate` if present), and `PanelTemplates_SetNumTabs` / host selection handling. Allocate after the last occupied ID and global tab name. Observe tab changes to release the content area. Preserve handlers and frame levels.

### WoW Forever · AuctionHouseFrame

```text
+ Auction House ------------------------------------------------------ X +
| [Opportunities] [Finance]                                   [Settings] |
| Auctionator full scan today                   Unknown house, 15% cut   |
| Item / quantity      Unit cost   Sale/unit   Profit   Margin  Trend    |
| Sell from your bags                                                    |
| [icon] Silk Cloth x20    10s        20s     1g 40s    70.0%   .--.     |
|        Medium   15% cut assumed   Auctionator today            [Sell] |
| Buy to resell                                        Budget / planned  |
| ...                                                             [Buy] |
| Selected item: purchase or vendor basis, daily prices, fees, reasons   |
+------------------------------------------------------------------------+
 [Host tabs...] [Auctionator tabs...] [SellThat]
 [Silk Cloth x20   Projected 1g 40s   Medium   15% cut assumed   Sell next]
```

Register with the host's tab system if available (p09 probes `AddNamedTab`), else use its actual `Tabs` collection and compatible panel tab template. Follow display-mode changes as well as tab clicks. Use the strip's actual edge, orientation and overflow behavior. Item and commodity sale forms belong to the host and Auctionator. Neither requires a new SellThat page.

On both clients, discover the frame and methods after AH UI load. Recheck once other addons have installed their tabs, including late loads. Register once per frame, retain the selected owner's tab and reanchor only SellThat's tab. Prefer native overflow. If tab registration or available space fails, place a single **SellThat** button beside **Sell next** opening the standalone host. Restore the tab when supported. A fallback button is degraded access, not acceptance of native tab support. Blizzard sources illustrate the host patterns. Check the installed builds before choosing templates. [Legacy auction UI](https://github.com/satan666/WOW-UI-SOURCE/blob/master/AddOns/Blizzard_AuctionUI/Blizzard_AuctionUI.lua) · [AuctionHouseFrame source](https://github.com/Gethe/wow-ui-source/blob/live/Interface/AddOns/Blizzard_AuctionHouseUI/Shared/Blizzard_AuctionHouseFrame.lua)
### Standalone · both clients

```text
Era /st, compact                         Forever /st, same initial size
+ SellThat ----------------------- X +   + SellThat ----------------------- X +
| [Opportunities] [Finance] Settings |   | Opportunities [Finance]  Settings |
| Open the auction house to trade.   |   | [Realm total v]    [Last 7 days v]|
| Full scan today    [ ] Show hidden |   | On hand        Game money, today  |
| Sell from your bags                |   | Daily balances          __.--     |
| Silk Cloth x20   1g 80s    90.0%   |   | Included characters               |
| High   Auctionator today    [Sell] |   | Source         In     Out     Net |
| Buy to resell                      |   | ...                               |
| ...                                |   | Flip profit  Projected   Realized |
| Selected item                    v |   | Results with no match           v |
+------------------------------------+   +------------------------------------+
```

Either page works on either client. Start at 620 × 400 logical units, center and clamp to screen. Resize from the bottom corner and drag by the title. Use a plain Frame with native title font, the shared Close button and Escape via `UISpecialFrames`. Keep content in a vertical scroll area. Use compact rows whenever column labels or translated amounts do not fit, including a narrow Forever AH. Switch to the wide layout by measured content width. Never require horizontal scrolling to reach the action.

## Opportunities

The first line gives full-scan source, age and house assumption. Use “Full scan today. Time unknown.” for day-only evidence of a scan and “Scan time unknown.” when completion is unconfirmed. Give the sweep's coverage as “Tracked items only” if Auctionator cannot enumerate the scan. Keep the item price age on each row. A recent scan may contain an older item price.

Show **Sell from your bags** first and **Buy to resell** second. Mark a purchased lot **Bought to resell** within the first list. Rank each list by projected stack profit, descending, using the displayed plan quantity before ranking flips. Break ties by item ID, then stable stack or lot key. The bar takes the first eligible sell row. Keep the selected row by identity during refresh and retain keyboard focus if rows move.

| Row element | Reading and behavior |
| --- | --- |
| Identity | 28 × 28 item texture, localized name in native quality color, quantity in a separate column. Show quality as text in detail. Until cached, use the question-mark icon and “Item %d”. Refresh when item data arrives. |
| Unit cost / sale | Flip shows today's buy price and the expected resale price from the trend. Owned stack shows its recorded purchase unit cost, or **Vendor value** if that is its basis. Label the expected sale price **Sale per item**. A vendor basis must never look like a purchase invoice. |
| Projected profit / margin | Right-align signed stack profit, rounded down to silver, beside margin on the basis. Use signed text and g/s/c units. With a known zero basis, show “Margin unavailable. Item cost is zero.” Keep the Rules qualification result. |
| Trend | Wide rows show a small daily price trace. Compact rows move the trace and both unit prices into the selected detail directly below the list. Give the period, observation count, dated values and median there. |
| Evidence | Second row line always gives confidence, applicable caution badges and price source/age. Detail identifies bag quantity from the latest bag read, purchase from its invoice date or vendor quote from its read date, and the house/cut source. Show the observation day if exact time is unknown. |
| Action | One native button per eligible row, **Sell** or **Buy**. Clicking the row selects readable detail. It cannot start a trade. In standalone outside the AH the button is disabled and the header explains why. A hidden row has its reason in the action space. |

Example for the Era row above, with illustrative faction-house inputs. The player can read this pane with the mouse or keyboard. The item tooltip remains available on the icon.

```text
Silk Cloth · Common · 20 in bags                  Confidence: High
Vendor value per item     10s          Game vendor price, today
Sale per item             20s          Auctionator today / 14-day median
Projected stack profit    1g 80s       Faction house, 5% cut per item
Margin                    90.0%        Basis: vendor value
Daily unit prices         .--.__.--    10 price days in 14 days
[Daily prices]                         Deposit at risk: unknown
```

**High**, **Medium** and **Low** are p06 ratings. Detail shows price days in window, high/low spread, share of observed scan days containing the item, and the factor that limited the rating. Few price days, wide spread or a provisional price can cap confidence at Low. Unknown scan coverage or house caps it at Medium. Explain missing evidence in words. These ratings describe price evidence, not a probability of sale.

Use **Provisional** with “The sale price uses the current price. There are too few days for a trend.” Use **15% cut assumed** with “The auction house type is unknown. SellThat uses a 15% cut.” A known neutral house shows **Neutral house, 15% cut** without the assumption badge. Show **Estimated deposit** beside an estimate of deposit at risk. Exclude it from projected profit on a successful sale.

**Sell groups** list every owned item once, in this order: Meets your profit goals, Kept or unavailable to sell, Needs a price or cost, Better at a vendor, Below your profit goal, Below your return goal. The first reason in that order places the row; detail shows the others. Items whose observed price days in the lookback are fewer than `minPoints` go to a final collapsed **Waiting for price days (%d)** disclosure (zero days included), labeled **Low trust** with “Price seen on %d days. Your setting requires %d days.” and inspection only. **Other scan results (%d)** does the same on Buy. This is the one confidence exclusion on Sell and Buy: it is never decided by a provisional price, a wide spread or a low score, which are labels. Recommendation actions, Sell next, bag marks, tooltips, the buy plan and the shopping list need money qualification and trust to pass. Suppress projections that lack valid inputs everywhere. A flip with insufficient trend data gets no projection. An acquired flip follows the same gates as other bag items.

Show **Budget**, **Planned cost** and source (“Gold on hand today” or “Fixed budget in Settings”) above buys. A quantity supplied by the setting reads “Planned quantity. Stock is unknown.” Label a partial pick **Limited by budget**. Provide **Write shopping list** as a group action at the AH. Explain “This replaces the SellThat: Flips shopping list.” Show the number exported and the number missing item names. Keep the rest of the player's lists intact.

## At the auction house

1. **Open → first post.** Opening the AH reveals the bar without selecting a tab. Show icon, name, stack quantity, projected profit, margin, confidence, price age/source and applicable cut assumption. Wrap metadata to a second line. With a valid stack and working Selling hand-off, click **Sell next** (1). Auctionator opens Selling with that stack and its own price and duration controls. Review them and click Auctionator's **Post** (2). This target starts after the AH opens and assumes the displayed terms are acceptable. Honor any confirmation the client requires.
2. **While staged.** Disable repeat staging of the same stack. Recheck bag slot, item, quantity, eligibility and AH session at the click. If the stack changed, refresh and require a new choice. Advance only after a confirmed post and refreshed inventory. Cancelling a form leaves the item eligible. If direct staging is unavailable, open Selling when possible and say “Select the stack in your bags. Check the price in Selling.” Never count a hand-off as a post.
3. **Buy.** Select **Buy** for an exact item and planned quantity in Auctionator Shopping. If direct search is unavailable, write the single-item list and say “Open SellThat: Pick in Auctionator Shopping.” The player chooses a live listing, checks quantity and price, and buys there. Do not convert a cached price or shopping list into an order.
4. **Scan.** If full-scan age is unknown or exceeds the reminder setting (24 hours by default), show one dismissible notice per AH visit. A dismissed notice leaves the scan age visible. **Run full scan** starts Auctionator's own scan only where a tested user-click entry point exists. Otherwise label the single action **Open scan tab** and say “Select Full Scan in Auctionator.” Never mark the scan complete when the player clicks. Invalidate old rows on expiry, show the pending state, then publish refreshed results together.
5. **Return.** The player can select SellThat again without losing selection or scroll. Closing the AH drops the visit reminder and staging state. No delayed click, automatic bid, buy, post or confirmation occurs.

## Finance

```text
[Realm total v]  [Last 7 days v]       Game money · last record today
On hand at end of range                                  125g 10s 03c
Daily balances                                 [Chart] [Daily values]
125g |                ____o            Dec 7    Realm total
100g | o____o________/                 Included characters (2)
     + Dec 1 -------- Dec 7            Aster · Dec 7    Birch · Dec 5

Money by source                        Received         Paid         Net
Auction house sales                        ...           ...         ...
Auction house purchases                    ...           ...         ...
[other sources]                            ...           ...         ...

Flip results                     Finished      Projected        Realized
Matched flips                         ...            ...             ...
Open postings ...     Bought and unsold ...     Missing cost or deposit ...
Sales without a matching posting ...                         Net received ...
```

Default to the current character and **Last 7 days**. Scope menu contains characters with records on this realm and **Realm total**. Range menu offers **Today**, **Last 7 days**, **Last 30 days**, **Last 90 days**, **All recorded days**. Use the Rules day boundary and inclusive end date. End today's series at the latest observation. Show the actual dates. One scope/range selection governs chart, source totals and completed flips. Label the open inventory/posting block **Open now** independently of the range.

**On hand** is the character's measured purse balance. Plot the last observation of each day. For a realm day use the latest known balance on or before that date for each included character. Exclude characters before their first record. List each included name, balance and last observed day for the selected point, including offline characters. Mark carried balances **Last known**. When a character first enters coverage, label that day in the table. Only draw a realm point on a day with a record from at least one included character.

**Money by source** explains movement over the range. Display three right-aligned columns, **Received**, **Paid** and signed **Net**, with a total footer. Keep the closing on-hand balance above the table. Selecting a source switches the graph to that source's daily signed net, with a labeled zero axis. Select **On hand** to restore balances. Put the unit, scope and mode in the chart title.

| Source in display order | Evidence for assignment |
| --- | --- |
| Quest rewards | Money delta matched to a quest reward. |
| Auction house sales | Gross sale on a collected seller invoice when its components reconcile to cash received. |
| Auction house purchases | Actual cash paid for an identified auction purchase. Buyer invoice supplies basis and confirms identity. |
| AH deposits and cuts | Paid posting deposit, returned deposit and actual invoice cut. Show each component in detail. |
| Vendor sales / Vendor purchases | Two rows. Match merchant sale or purchase to the observed money change. |
| Loot | Coin received from confirmed loot. Item vendor value is outside cash flow. |
| Mail and trade | Cash sent or received by ordinary mail or trade. Show direction. Auction mail uses the AH categories. |
| Repairs | Actual player-paid repair bill. Guild-paid repairs have no purse outflow. |
| Other / unknown | Observed change with no reliable source, or the unresolved remainder of a mixed change. |

Attribute each change once. For example, a 10g sale with a 50s cut and a 20s returned deposit puts 10g in sales received, 50s in fees paid and 20s in deposits received. Those entries explain the 9g 70s received. The earlier 20s posting deposit belongs on the day paid. An expiration records a lost deposit in flip results without charging the purse a second time. A buyer invoice must not charge again for money already spent. A transfer between tracked characters records each observed side on its own day and character. Do not infer a matching transfer from equal amounts alone.

Give each source total its coverage dates and origin in the selected detail. Before tracking starts, show “No source records for these dates.” For partial ranges, show “Source records start on %s.” Use zero only for covered periods with confirmed zero movement. Do not assign the first observed purse balance to income. After a gap, show the next balance as a new observation and identify any unobserved interval. A coverage change can move the realm balance without an income event.

**Flip results** compares the projection stored at posting with realized profit for the same finished flip postings, filtered by character and finish date. Show matched count and both totals, then item, quantity, posting date, finish date, basis, deposit evidence, projected and realized in a selectable ledger row. Keep bid-only postings labeled **Minimum bid used**. Resolve matched sales from collected invoices and an identified expiry/cancellation from the actual lost deposit. Display realized money to the copper. Put finished rows missing basis or actual deposit under **Incomplete results**. Report open postings and unconsumed bought lots separately. Show unmatched sale count and exact invoice net separately, without claiming flip profit. Keep the existing all-postings comparison available below the flip subset. The subset is already included in that total.

## Drawing and controls

| Element | Native construction and limits |
| --- | --- |
| Navigation and notices | Host tab template or compatible PanelTabButtonTemplate. For report pages use selected native tab buttons or paired UIPanelButtonTemplate controls with a visible selected state. Use a UICheckButtonTemplate for Show hidden, ordinary panel buttons for actions and a shared close button for dismiss. |
| Lists and detail | Use ScrollBox with CreateScrollBoxListLinearView and a native scrollbar where supported. Else use HybridScrollFrameTemplate or p09's FauxScrollFrameTemplate. Rebind a pool sized to visible rows plus one. A UIPanelScrollFrameTemplate detail pane wraps long text and names. Use a native dropdown or AceGUI Dropdown for scope/range. |
| Item price sparkline | In a 64 × 18 unit plot draw at most 30 daily observations in chronological order, one per trend-window day. A dot means one observation. A horizontal segment means equal observed prices. Break lines across missing days. Scale to local observed min/max and label these in detail. Show median only if Rules supplies it. Daily prices opens the dated numerical list. |
| Gold graph | About 120 units high. Use one selected series, currency axis labels and start/end dates. Balance scale covers observed min/max, flow scale includes zero. Center a flat series and label its value once. For long ranges partition by time and retain actual extrema in time order plus endpoints, at most 120 points in all. Preserve gaps even if this requires omitting a short segment. Daily values always contains the full series. |
| Plot primitives | Use pooled Frame:CreateLine regions with start/end anchors and thickness 1–2 units. Where absent, use pooled single-color textures, rotated between adjacent points when supported. With neither line nor rotation support, show small texture dots at observed positions. If drawing is unavailable, default to the daily values table. No external graph library. |
| Plot interaction | Click or focus a date in Daily values to select it and show exact value, source, date and character coverage. Pointer hover on a plotted point shows the same detail in GameTooltip. Use date gaps, signs and text labels without depending on color. |
| Refresh | Cache geometry by series revision, scope, range, window and pixel bounds. Rebind only visible sparklines. Redraw on a changed input, first show, resize end or day rollover. Coalesce scan and money bursts into one visible refresh. Update hover text without rebuilding geometry. Hidden views allocate no plot work. No per-frame polling. |

## Appearance and accessibility

Use 4-unit spacing, 8-unit compact insets, 12-unit content insets and 16 units between sections. Use GameFontHighlight for values, GameFontHighlightSmall for metadata and GameFontNormal for native headings. Respect UI scale and existing fonts. Wrap long names, actions and help. Keep native control chrome on Blizzard and Auctionator frames.

| Meaning | Named color and second cue |
| --- | --- |
| SellThat opportunity, High confidence, selected balance | Sky blue (#67C8F5). Use a corner square on bags, the word **High** on rows and a labeled line on charts. |
| Medium confidence, provisional or assumed cut | Amber (#E9B65C). Each condition has its own complete text badge. |
| Low confidence label, Low trust or unavailable | Gray (#AAAAAA). A passing row with a Low label keeps its action. A Low trust row shows **Low trust**, the reason and no action. |
| Actual loss or negative net | Muted coral (#E89180), minus sign and a Paid or Net label. Gains use light gray text with a plus sign when signed. |
| Surfaces and ordinary text | Classic by default: very dark gray (#0E0F11), warm white text (#FFF0CF), muted text (#C2BDB3). The color themes replace them. Black changes only the surface. Native item quality retains its own color and written quality. |

Use text badges with spacing, without bright blocks. KeepThat owns purple and green category marks. Put one small sky-blue square at the bottom-left inside a qualifying bag icon, away from stack count and top marks. Use an owned texture, mouse-transparent, and remove it when the button is recycled or the opportunity expires. Exclude confirmed KeepThat hoard items from selling. If its mark API cannot answer, show “KeepThat marks are unavailable.” in integration status and never claim an item is safe to sell on that basis.

Append one **SellThat** line to the native item tooltip for an eligible item, e.g. “SellThat projects 1g 80s profit for 20 items. Auctionator price today.” Include the rating and applicable cautions. Shift reveals the basis, unit price and trend evidence. The report detail supplies the same information without requiring Shift or hover. Never repaint the host icon, remove another tooltip line or initiate a scan from a tooltip.

Offer a native surface color picker and independent background, text and icon opacity for SellThat-owned visuals. At zero background opacity hide owned fill, outline and backdrop textures. At zero icon or plot opacity hide those textures and retain the readable table alternative. Apply text opacity to badges and amounts too. Keep appearance controls reachable through settings even when the report is fully dimmed. Preserve native focus indicators, mouse-wheel scrolling, visible selection and button labels. Provide keyboard navigation within the focused report, Enter/Space on the focused control and Escape to close the active window. Release keyboard input when focus leaves.

## Settings

```text
+ SellThat ------------------------------------------------ X +
| Home           | 8 of your 33 bag items meet your goals for |
| Advanced       | a projected gain of 12g 40s.               |
| Appearance     | Strategy [Starter v]   Edit in Advanced    |
| Integrations   | Your buying limit for this scan is 43s 25c.|
| About          | [ ] Show items                             |
|                | [x] Show bag marks [x] Tooltip [x] Sell bar|
|                |                        [Cancel] [Apply]    |
+-------------------------------------------------------------+
```

Open from **Settings** or `/st settings`. Follow KeepThat's AceConfigDialog/AceGUI tree with a scrolling right pane, 600 x 460, sidebar about 175; without Ace, the same schema with native controls. Tree order: Home, Advanced, Appearance, Integrations, About. The author chose "Autopilot + one dial" on 2026-12-08 ([docs/ux-settings-v4.md](ux-settings-v4.md)).

| Page | Controls and help |
| --- | --- |
| Home | The strategy dial (Starter, Balanced, Strict; Custom shows read-only after a number was edited, with **Edit in Advanced**). Starter is the new-account value. Presets: Starter 3 days / 10s / 10s per 1g / 5%, Balanced 5 / 50s / 20s / 10%, Strict 7 / 1g / 30s / 5% (days, profit per stack, profit per 1g of cost, buying limit share). The result line, this scan's buying limit in gold, the **Show items** disclosure and the where-to-show toggles. No individual number. Apply and Cancel. |
| Advanced | First the Custom group: price days needed, profit per stack, profit per 1g of cost, buying limit (share or fixed), write the shopping list. Then the scan options: look back, price age, units per purchase, remind hours, auction house fee. Editing a Custom value makes the dial read Custom. Each field has **Reset** with its default. The pinned Sell preview stays here. Apply and Cancel. |
| Appearance | Theme, surface color, background/text/icon opacity and preview. Live. |
| Integrations | Auctionator, KeepThat and auction house tab status. Live. |
| About | Purpose, installed version and commands. |

The Sell goals, Buying budget and Finance pages are gone. The old ids sell, budget and finance still open Advanced (at price days, or the buying limit) or Home. The report notes "Change price days", "Edit sell goals" and "Edit buying budget" open Advanced at the matching Custom field. The per-character coverage text of the old Finance page is on the Finance report page under **Recorded characters**.

## Empty and error states

Use these complete localized strings in the affected section. Keep other reports accessible. Handle loading before deciding whether a completed list is empty. Show only the most relevant action for each message.

| Condition | Exact copy | Action or effect |
| --- | --- | --- |
| Auctionator missing | “SellThat cannot find Auctionator. Enable Auctionator to scan prices and trade.” | Disable market actions. Finance and dated history remain readable. |
| No recorded full scan | “SellThat has no full scan on record. Run a full scan in Auctionator.” | Scan action at the AH. Keep valid bag evidence visible. |
| Scan past reminder interval | “The last full scan is old. Run a full scan in Auctionator.” | Once per visit. Independently enforce each item's price-age rule. |
| Stale item price | “The price is too old. Run a full scan in Auctionator.” | Hidden reason. Clear the projection, action, mask and tooltip recommendation. |
| Nothing qualifies | Sell: “None of your %d bag items meet your goals. Check the reason beside each item.” Buy: “No checked purchases meet your profit goals.” | Lead with the first nonempty group. Offer **Edit sell goals** or **Edit buying budget**. |
| Sweep loading | “SellThat is reading prices. The buying plan will update when the scan is ready.” | Buy only. Keep scan age visible and Sell rows usable. Disable Buy actions on pending rows. |
| Item loading | “The item details are loading.” | Keep stable item ID and selection. Disable actions that require missing data. |
| Too little history | “There are too few price days for a trend.” | Show recorded days and required days. No flip amount. |
| Outside the AH | “Open the auction house to trade.” | Disable Sell, Buy and list export. |
| Stack moved | “The stack changed. Select the stack again.” | Refresh the queue and selection. |
| No gold records | “SellThat has no gold record for this character.” | Keep scope selector available. |
| No finished flips | “No flips finished in this period.” | Show open items separately. |
| Unconfirmed hand-off | “Open Selling in Auctionator. Select the stack in your bags.” | Leave all trade controls with Auctionator. |

## Addon pattern survey

| Reference | Adopt in SellThat | Avoid here |
| --- | --- | --- |
| Auctionator | Keep Selling, Shopping, full scan and exact shopping lists in their familiar AH workflow. Use a final peer tab and standard buttons. | Duplicating its order form or drawing a scan progress estimate from elapsed time. [Auctionator](https://www.curseforge.com/wow/addons/auctionator) |
| Journalator | Open recorded results from a compact summary. Distinguish posted, sold and expired activity. | Mixing personal sale history with price confidence or creating a tab per event type. [Journalator](https://www.curseforge.com/wow/addons/journalator) |
| Accountant Classic | Use a period selector and a source table with aligned income and expense columns. | A simultaneous grid of every reporting period at AH width. [Accountant Classic](https://www.curseforge.com/wow/addons/accountant-classic) |
| Broker_Gold / ElvUI gold datatext | Use the compact purse value as the headline, with character amounts in detail. | An always-on datatext, broker dependency or second launcher. [Broker_Gold historical usage](https://www.wowinterface.com/downloads/fileinfo.php?id=15028&page=3) · [ElvUI datatext defaults](https://github.com/tukui-org/ElvUI/blob/main/ElvUI/Game/Shared/Defaults/Global.lua) |
| Altoholic | Put named characters under a realm summary and allow selection of one character. | A full account inventory browser in the auction house. [Altoholic](https://www.curseforge.com/wow/addons/altoholic) |
| Bagnon / BagBrother | Borrow the money tooltip's short character/amount list for realm coverage. Add each record's age and provide the same list on selection. | Taking over the bag money tooltip or depending on another addon's saved balances. [Bagnon money display](https://github.com/Jaliborc/Bagnon/issues/566) |
| OribosExchange | Put the price context next to an item and identify the observation window. | Importing regional medians or treating an external price as a current local quote. [Oribos Exchange](https://www.curseforge.com/wow/addons/oribos-exchange/) |

## Implementation notes

| Element | Available in this repository | Required for the design |
| --- | --- | --- |
| Hosts, bar and settings | UI/Report.lua already builds both reports. UI/Window.lua hosts standalone. UI/AHPanel.lua attaches a side panel. p09 supplies tab paths, p04 the queue, p07 settings. | Share view state, mount the tab in the actual host, revalidate on late tab creation, add the owned bar and settings schema/renderer. Check Ace availability in packaging. |
| Item rows and budget | Model/Engine.lua supplies quantity, basis, expected price, margin, flags and reason. Model/Flips.lua supplies budgeted picks. Core and Auctionator cache names and daily prices. | Join plan rows to their price evidence, stack/lot identity, icon, quality, observation dates, basis source and quantity origin. Keep valid selection when a name arrives. Preserve reasons for filtered and budget-excluded rows. |
| Confidence and trend | Daily prices in SellThatDB.prices. p06 Model/Confidence.lua and UI/Explain.lua specify rating factors. | Record distinct scan days and coverage separately from item observations. Pass per-window factors and cap reason to all views. Keep unknown coverage explicit. Use verified history only when its field meanings and dates are known. |
| Prices and fees | Model/Rules.lua, Model/Format.lua and the profit-rules spec govern projection, cut, margin, display rounding and invoice math. | Request model outputs for displayed quantities, including unknown/estimated fee flags. Put new financial arithmetic through spec, oracle and Rules before use. UI maps values to text or plot coordinates only. |
| Clicks and reminder | Integrations/Auctionator.lua supports price/age, list export, single-item list and scan-tab navigation. Core distinguishes timestamped updates from a day inferred by a sweep. | Probe full-scan completion and start independently. A DB change alone does not establish completion. Probe staging on both clients, including an identified bag stack and Forever commodities. Guard optional Auctionator calls in its integration with pcall and caller ID SellThat for public calls. |
| Client evidence | Legacy post/deposit functions on Era. Forever exposes C_AuctionHouse item/commodity functions. Both use GetMoney and inbox invoices. | Select each path by function availability. Read game events, item metadata, fee quotes and mail through Core/Adapter*.lua. Confirm duration units, actual posting outcome, house detection, invoice count/order and deposit paid. Keep estimated deposit distinct from evidence of a realized loss. |
| Balance series | Model/Gold.lua records daily closes per Name-Realm, throttles changes to 60 seconds, and carries known balances forward for realm points. | Expose per-character last observation day for each point and coverage changes. Filter to available retained history. Keep date resolution truthful for older records. |
| Source table and chart | The existing PLAYER_MONEY handler samples balances. Daily closes do not identify what caused a change. | Add an unthrottled before/after purse observation per money event. Correlate same-character, timestamped merchant/repair, quest, loot, auction, mail and trade evidence. Commit each reconciled change once with direction, source, evidence ID and coverage interval. Aggregate by character, realm and Rules day. Keep mixed or ambiguous residuals unknown. Preserve the separate throttled daily-close recorder. |
| Realized flips | Model/Ledger.lua stores projected profit, basis, open/finished status, sale times, flip flag and aggregate unmatched sales. Core tracks purchases and unconsumed lots. | Add character/realm ownership, dated settlement for every outcome, stable deduplication, actual deposit provenance and individually dated unmatched amounts. Scope invoice matching by owner. Reuse the same comparable posting IDs for both totals. Historical records missing ownership, date or source appear under “Earlier records with limited details” and never enter an unsupported filtered total. |
| Mask and tooltip | UI/Overlay.lua, UI/Tooltip.lua and optional KeepThat integration exist. | Use one eligible-row set for queue, rows, bag mark and tooltip. Replace full-icon tint with the owned corner mark. Validate KeepThat mark access before claiming suppression. Localize every sentence as a complete literal L key. |

**Client acceptance.** On Era 11509 and Forever 16001, open the AH with Auctionator before and after SellThat loads. Check the final tab ID, selected page, overflow, AH close and return to Selling. Count actual clicks to the first confirmed post. Repeat with missing hand-off support, stale data and a moved stack. Check both hosts at narrow width, long translated labels, zero opacity and keyboard-only inspection. Reconcile a paid and refunded deposit, a purchase and collected sale, repeated mail events and a two-character transfer against purse changes. These are implementation checks. The prototype scores cover the offline harness and leave in-game rendering and hand-offs open.

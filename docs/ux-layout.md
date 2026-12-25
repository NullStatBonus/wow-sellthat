# SellThat layout sheet

The [integration guide](design-integration.md) records the selected trading design. [Layout.lua](../SellThat/Model/Layout.lua) defines the geometry. Use the [study](mockups/trading-room.html) to compare workflows. The reference sizes below are test inputs.

## Host rectangles

Dimensions are logical UI units at scale 1. A rectangle `(x,y,w,h)` anchors its TOPLEFT to its named parent's TOPLEFT with WoW offsets `(x,-y)`. Width and height include padding. Right and bottom margins stay fixed when the host resizes. For physical pixels, multiply by the frame's effective scale and round shared edges once. Blizzard frame sizes below are **approximate design inputs**. The insets are proposed reservations, not measurements of builds 11509 and 16001.

| Surface and parent | Outer frame | Report R inside outer, or settings content | Ownership and construction |
|---|---|---|---|
| Era AH, AuctionFrame | Existing frame, approx. 832 × 447 | (20,72,804,339), right 8, bottom 36 | Plain page frame spanning the browse panes, inside the legacy artwork. Release Browse, Bids and Auctions content via tab selection. Keep external side panels outside R. |
| Forever AH, AuctionHouseFrame | Existing frame, approx. 800 × 538 | (8,28,784,502), right 8, bottom 8 | One full-width page in the host tab system. CategoriesList and ItemList belong to the inactive browse page. Use their combined content bay. Parenting to either list would lose the other half. |
| Standalone, both clients | Shared movable window, centered by default, 620 × 400 fallback | 570 × 334 at fallback size | Use the LTT content slot. |
| Settings, both clients | Shared settings window | LTT measures available page space | Shared navigation, controls and page recovery. |

Measure the actual content bay after layout. Intersect the proposed R with its free interior if a skin, side panel or interior tab strip consumes space. Reflow on size, font or tab-strip changes. Mount one report in R. Native tab selection must retire the previous page's visuals **and hit regions**, including when SellThat's background opacity is zero. On departure, let the host restore its page.

| AH tab | Anchor, size and template |
|---|---|
| Era | Next frame after AH show, use first free trailing AuctionFrameTab ID after Blizzard and addon tabs. Use the installed AuctionTabTemplate or matching PanelTabButtonTemplate. LEFT to last tab RIGHT, same y, native seam overlap (−8 if matching p11's legacy strip). Match preceding tab height, size label to measured width + 24. |
| Forever | Use host tab registration when present. Host owns the anchor, size and overflow. For a compatible manual Tabs strip, copy the last peer's template, orientation, spacing and height, size label + 24. Recheck after late addon tabs arrive. |
| Either | Use the host's overflow if available. If registration fails or the tab would cover another control, expose the bar's SellThat button. Restore the tab when space returns. Leave the current selection alone on AH open. |

Auctionator keeps full scan and sale controls on its own pages. Journalator groups historical activity in a summary with drill-down. Place one peer tab on the native strip and one shared report inside it. When a replacement AH hides the native frame, hide its attached bar too. [Auctionator](https://www.curseforge.com/wow/addons/auctionator) · [Journalator](https://www.curseforge.com/wow/addons/journalator) · [Blizzard display-mode source](https://github.com/Gethe/wow-ui-source/blob/live/Interface/AddOns/Blizzard_AuctionHouseUI/Shared/Blizzard_AuctionHouseFrame.lua)

## Navigation and Today

Keep feedback, Quick Scan, Live Changes and Settings above the current task. Reserve space for the full scan reminder only while shown.

The sidebar occupies 19% of the report width rounded down, limited to 144–180 units. Each of the five destinations keeps a fixed position with one summary line. Hover over truncated text for the full summary. A gold edge marks the active destination. The content starts after the sidebar. Today reserves 24 units for the scrollbar. The [selected study](mockups/today.html) uses design B with the next action highlighted. Three cards share the width equally with 10-unit gaps. Below 548 available units after padding and scrollbar, stack them with 8-unit gaps and wrap the four financial values into two rows. Align each text slot to its tallest entry. Use matte cards, a gold edge on the next review and one divider above unboxed balances. Live Changes keeps the full content area. Today orders reviews by sale, vendor deal and resale. Each Today card identifies one example, reason, projected gain and action. A missing scan can take priority. Finance shows seven days of net gold for the selected sources. Matched flip results stay separate.

## Merchant companion

Reserve 70 units for status, counted tabs and column labels. Underline the selected tab. Keep the 160-unit detail and payout area fixed while the item list scrolls. Switch tabs without starting a sale.

## Settings and diagnostics

The Settings shell supplies the page title. Page content starts with a description or a control. Keep number, choice and money fields compact and right aligned where space permits. Let the shared layout stack fields at small widths. Link each provider directly under Integrations. Use underlined tabs for Advanced and a labeled preview in Appearance.

On About, keep Open log by its description and Copy snapshot with Library versions. If an earlier minor 17 loads first, its existing log card and separate copy command remain available. In Log, reserve space for search and its gap, pass the rest to history and keep one scroll area. Let the shared footer fit each command to its label and wrap when needed.

## Opportunities

W is the content width after navigation. H is the report height. These are the regions returned by `Lay.Opp`.

| Region | Position and behavior |
| --- | --- |
| Action `stepper` | Stage next, manage the shopping list or show a recovery action. Height 24 below H=420, otherwise 28. |
| Filter bar and `status` | LTT search and selectors share the filter bar. Keep scan and house status visible. |
| Column header and `list` | Share the same cell edges. Reserve 28 units for the shared list scrollbar and padding. |
| Selection detail | At W ≥ 624 set `split` for a side drawer. On smaller surfaces overlay the list and offer Back. |
| Scrollable `pane` | Measure wrapped text in the shared scroll area before refreshing its content height. |

| Host without reminder | Report | Sidebar | List row width × viewport height | Inspector width × height |
| --- | ---: | ---: | ---: | ---: |
| Era | 804 × 339 | 152 | 381 × 211 | 221 × 229 |
| Forever | 784 × 502 | 148 | 370 × 370 | 216 × 388 |
| Standalone fallback | 570 × 334 | Page selector | 526 × 206 | 554 × 224 overlay |

Keep item rows 40 units high. A click changes the inspector without moving later rows. Use the same horizontal positions for headers and cells. A compact row reserves 32 for the icon, 40 for quantity, 100 for projected profit, 64 for margin and 64 for the action. Give remaining width to the name. The evidence line contains confidence, source and warnings. At 708 usable units, add two 84-unit prices and a 68-unit trend if measured labels fit.

Show the reason before unit prices. Keep the full name, quantity, confidence, Pin, Ignore, applicable Gone action, price chart, day ranges, trend or limit and ledger evidence in the inspector. A new selection starts at the top. Empty results hide item actions. Keep the list and inspector scrollable independently. Pool only visible rows plus two.

## Sell next bar

Both AH frames use their actual width B. Normal height 40, plus 28 for a scan reminder or fallback launcher. Define an envelope from the host and all visible tab/overflow buttons, in host-scale coordinates. Anchor bar TOPLEFT to (host left, envelope bottom − 4) in screen coordinates. If that fails the screen-bottom check, anchor BOTTOMLEFT to (host left, envelope top + 4). If neither edge fits, use the standalone entry until moving or resizing the host frees an edge. Never anchor to an invisible tab. No bar on standalone or Settings.

| Region in bar | Rectangle | Era / Forever width |
|---|---|---:|
| Icon | (8,6,28,28) | 28 / 28 |
| Name, then quantity | (44,2,B−444,18), (B−396,2,40,18) | 388 / 356, then 40 |
| Projected profit and Review | (B−352,2,156,18), (B−188,8,80,24) | 156 and 80 |
| Confidence, price source/age, margin, badges | (44,20,84,18), (132,20,160,18), (296,20,84,18), (384,20,B−576,18) | 84, 160, 84, 256 / 224 |
| Sell next | (B−104,8,96,24) | 96 / 96, UIPanelButtonTemplate |
| Optional second band | (8,42,B−300,22) notice, (B−288,42,120,22) scan action, (B−164,42,24,22) dismiss, (B−136,42,128,22) fallback SellThat | Shared commands and close button. With no fallback give the notice another 132 and shift scan/dismiss right 132. |

An empty queue replaces the item fields with its reason. During staging, keep the same button slot and disable repeat activation. Wrap long notices, grow the band by measured line height, then rerun the envelope check. When the queue bar is disabled and native tab access fails, show only the fallback launcher in the reserved strip.

## Finance

Open Finance on Both in the standalone window and Auction House in the AH tab. Keep the player’s choice through page changes and resizes. Keep the same sidebar or compact page menu as other pages. Use a single row of Both, Vendors and Auction House cards with net totals and sparklines. Keep the cards under the scope and period controls. Scroll the headline, chart and detail links together. Daily values, cash flow, flip results and balances replace the overview inside the Finance column. Back restores the overview, filters and scroll position.

### Full history

Use shared scope and period controls, responsive summary cards and a shared chart. Keep signed values, known zeroes and gaps distinct. Daily values and ledger entries use bounded tables with keyed selection. Scroll longer detail without moving the surrounding viewport. A shared drawer restores the previous selection on Back.

## Settings and earlier designs

Settings v4 keeps its independent [settings contract](ux-settings-v4.md). The [screen review](trading-design-review.md) records why the report moved away from expanding rows. Historical prototype wireframes remain in Git history.

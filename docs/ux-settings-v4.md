# SellThat Settings v4

Settings answers “What would my strategy change?” The report answers “Which items, and why?” Use **zero item lists in Settings**. The report already owns item grouping, reasons, selection and trading actions. Even the Appearance sample uses a single icon, label and amount.

Settings opens on Home. Vendors and Auction House each have a page. Finance coverage belongs in the Finance report.

## Home

Read down the page in this order. Quoted text is visible copy.

| Label | Control and one-line help or output |
|---|---|
| Features | One check box each for Vendors and Auction House. |
| Strategy | Three preset cards. “Choose goals for selling and buying.” |
| Result | One summary sentence, e.g. “8 of 33 bag items qualify for a projected 12g.” |
| Buying limit | Read-only. “Your buying limit is 5% of carried gold (43s).” In fixed mode show the coin amount alone. |
| Show in report | Button. Opens the Sell report. |
| Edit in Advanced | Button beside it. Focus the first Buying rules field. |
| Display | Check boxes for the minimap button, bag marks and tooltip line. |

Show Strategy and the result preview when Auction House is on. Show **Custom** as its read-only current value after an individual goal edit. Selecting a named strategy saves all four values and share mode in one change.

| Strategy | Distinct price days for Sell and Buy | Minimum gain per stack | Minimum gain per 1g of cost | Share of carried gold |
|---|---:|---:|---:|---:|
| Starter (new account) | 3 | 10s | 10s | 5% |
| Balanced | 5 | 50s | 20s | 10% |
| Strict | 7 | 1g | 30s | 5% |

When a strategy needs more price days than the current lookback allows, offer **Extend and apply**. State the current and required day counts. Accepting increases the lookback to the minimum needed and applies the strategy as one edit. Cancel leaves the settings and Undo record intact. Manual edits and slash commands must keep the lookback at least as long as the required price history. Opening an older profile with a shorter lookback extends it to preserve the required price days.

Refresh the result from the current settings. Compare the old and new buying limits on the same gold snapshot after a strategy change. For missing gold show “Waiting for your carried gold.” For missing observations show “Run a full scan in Auctionator.” For empty bags show “Your bags are empty.” Use a zero count only after evaluation. **Show in report** opens Sell at the qualifying group using applied settings. The report uses the strategy just selected. Restore focus on return.

## Vendors

Group merchant window, automatic Junk sales and chat receipts first. Show tab, confirmation, visit total and history controls when the window is on. Keep **Junk protection** collapsed until opened or linked directly.

## Auction House

Group the sell bar, shopping list, staging, tab and scan reminder here. Show the interval when reminders are on. Accept 1–720 hours and default to four.

## Advanced

Use three underlined tabs, **Buying rules**, **Scan options** and **Debug**. Open the tab that contains the requested field. Display only the active budget input in Buying rules. Scan policy applies across the report, independently of optional Auctionator actions.

| Section | Label | Control | Visible help |
|---|---|---|---|
| Buying rules | Price days needed | Integer slider, 1–30 | “Count each day with a price once for selling and buying.” |
| | Profit per stack | Money input | “Set the smallest gain per stack after fees and cost.” |
| | Profit per 1g of cost | Money input | “At 20s per gold, a 2g cost must earn at least 40s.” |
| | Buying limit | Select | “Choose a share of carried gold or a fixed amount.” |
| | Percent of carried gold | Slider with a number box, 0–100% | “Limit one scan’s purchases to this share of your gold.” |
| | Amount to spend | Money input | “Limit one scan’s purchases to this amount.” |
| Scan options | Price history to use | Integer slider, 1–30 | “Use daily prices from this period to find the usual price.” |
| | Maximum price age | Integer slider, 0–21 | “Zero uses today’s prices only.” |
| | Units to plan per purchase | Integer input, 1–1,000 | “Use this quantity when the scan omits stock.” |
| | Minimum items for a full scan | Integer input, 1–100,000 | “Count the scan as full after this many items have prices today.” |
| | Auction house fee | Select | “Automatic uses 15% when the house is unknown.” |

Fee choices are Automatic, Faction house (5%), Neutral house (15%) and Unknown (15%). Keep the last valid value and explain invalid input. Use Undo last change for a committed edit.

Reserve percentages of gain for the report. Format Rules’ margin in basis points exactly once through the percent formatter. For 1g cost, 10s projected gain reads **10% gain**. A genuine 100g gain on 1g reads **10,000% gain**. Allow grouped digits to wrap with their label. For zero cost show “Margin unknown (zero cost).” Buying rules accepts money per gold and preserves basis-point precision.

## Integrations

Link directly to each provider under Integrations. Open Auctionator for the group shortcut. Show the observed provider status separately from the saved enable preference. Preserve dependent preferences when disabled.

| Child | Contents in display order | Effect in the report or game |
|---|---|---|
| Auctionator | Show the price provider status and a button to open Auction House settings. | The player can check availability and reach the auction controls. |
| KeepThat | **Enable KeepThat**, status and the effect on each sale type. | A loaded provider must explicitly clear merchant sales. Turning the integration off bypasses KeepThat for auctions only. With no provider loaded, SellThat uses its own checks. |
| CheckThat | **Enable CheckThat**, status and reporting availability. | Reporting requires an active provider with a Report function. A failed provider cannot report, even if the switch is on. |
| Outside price data | Show availability on the index and detail page. For old data, show the age and the same refresh instruction as chat. | The existing reminder threshold determines staleness. |

For an optional addon that is off, leave its Enable checkbox operable. Hide dependent options and label its status “Turned off.” When enabled but unavailable, disable dependent controls and give the reason. Keep text readable in both states. A session failure takes precedence over detection. Show the effect on the page and keep diagnostics in the log.

## Ignored items

Restore one item immediately. For **Restore all**, use the shared confirmation with the current account-wide count. Cancel or leaving the page preserves the list. If membership changes before confirmation, require a fresh review even when the count stays the same. Restoring items does not start a sale.

## Presentation

LTT form rows set every edge, width and gap. Pages are 600 wide at most, rows are 8 apart and a heading has 24 above it. Put one help line of at most 100 characters under the page title and never repeat it in the page. Use a check box for on and off. Use a slider with a number box for short ranges and a number box alone for long ranges. Put units after the value. Integration pages start with **Status** and **Available**, **Not installed** or **Turned off**, then the check box, then the details. Price data that is too old says **Stale**. An addon that is present but does not work says **Failed** or **Unavailable**.

Appearance has the **Theme** tab of LTT and a **Report window** tab with **Show sample**, **Lock position**, **Move** and **Reset position**. During a move, **Done** saves the position. **Cancel**, a page change, a lock or another profile restores it.

All launchers select a page in one LTT settings window. Start with Home. End the Addon section with Advanced, Profiles and About. Use public feature and integration pages, appearance controls, an inert preview and one shared Profiles page. SellThat validates and stores settings. LTT supplies a single confirmation for profile actions. A failed page offers Retry and leaves saved settings unchanged.

## Saving and undoing changes

Save valid changes immediately. Offer **Undo last change** in the shared settings window for an eligible change.

Checkboxes and selects take effect on selection, sliders on release or a keyboard step, and colors on picker acceptance. Money and number boxes commit on Enter or focus loss. Validate the complete value first. For invalid input, show the reason beside the box and keep the last valid setting. Escape restores that value. Switching to a fixed budget without an amount opens the amount box and commits mode and amount together once valid.

Undo restores the preceding value and refreshes all affected controls and report results immediately. A preset, budget reset or slider drag counts as one edit. Restore all keys changed by that gesture, including an absent fixed limit. Keep one undo record across pages in the open Settings window. Each successful edit replaces it. Navigation, preview, rejected input and selecting the current value preserve it. Hide Undo after use. Close keeps saved changes and clears the undo record. If a slash command changes the other day limit, reject an Undo that would make the two limits incompatible. Undo affects settings only. A completed shopping-list write, for example, stays in Auctionator.

## Reference views

See the [approved flow inventory and checks](library-verification.md#libthatthat-17). Review changes with a working HTML example before editing presentation.

## Saved settings and routes

| Existing saved key(s) | Sole editor |
|---|---|
| `minPoints`, `minProfit`, `minMarginBp` | Advanced › Buying rules |
| `budgetBp`, `budgetCopper` | Advanced › Buying rules › Buying limit |
| `windowDays`, `maxAgeDays`, `flipQty`, `scanMin`, `house` | Advanced › Scan options |
| `mask`, `tooltip`, `minimap` | Home › Display |
| `surface`, `bgAlpha`, `textAlpha`, `iconAlpha` | Appearance |
| `sellBar`, `autoList`, `staging`, `ahTab`, `scanRemind`, `remindHours` | Auction House |

Add only missing enable flags, defaulting to true for KeepThat, CheckThat, staging, the auction house tab and scan reminders. Reuse `autoList`. Preserve explicit false, all numeric values, fixed budgets including zero, and absent `budgetCopper` for share mode. Derive the strategy from saved values. Opening Settings never reapplies Starter. Continue writing to the same account-wide settings table. Undo history and incomplete text exist only in memory. Migration creates neither an edit nor an Undo action.

Keep bare `/st` and `/sellthat` opening the report. Both accept `settings` for Home. Extend `settings <page-id>` to the lowercase page IDs including `vendors` and `auctions` and `settings integrations <child-id>` to `auctionator`, `keepthat`, `checkthat`, `outside`. Use the same paths for page selection in both hosts. Preserve `sell` → Advanced/minPoints, `budget` → Advanced/budgetMode and `finance` → Home within Settings. Honor explicit focus, routing moved fields such as autoList and remindHours to Auction House. Report links for days, goals and budget focus minPoints, minProfit and budgetMode. Preserve all existing get/set names and units, including minmargin in percent.

# SellThat trading screens

[Open the interactive study](mockups/trading-room.html) for old issue 66. Open the HTML file directly in a browser. The study uses fixed examples. It makes no requests to the game.

## Selected design

Choose **Use selected design**, then **Preview my blend**. The [integration guide](design-integration.md) records the implementation. The findings below describe the screens before the change.

## What to try

Select Sell, inspect Arcane Crystal, switch to the auction house and stage the stack. Cancel once. Stage again and select **Simulate confirmed post**. Check the next stack and Finance. Use **Reset sample bags** to repeat. Compare that path in each design. Can you still find the next stack? Can you tell whether anything sold?

Select Buy to Resell. Compare the verified pick with the speculative shard. Switch to stale prices. Check Finance. The lost estimate must leave the collected amount intact. Try Compact during the same task.

Use a preset at the bottom, then change individual answers. Preview opens your chosen /st page. Select Auction house and Reopen to test its entry point. Free text goes into the brief only. Browser storage can vary for local files. Save the text before leaving.

## Screen review

This review uses the current Lua source and [user guide](user-guide.md). It does not establish in-game clipping or player preferences.

| Surface | Observed behavior and design risk | Proposed change |
| --- | --- | --- |
| Settings | [Settings.lua](../SellThat/UI/Settings.lua) gives a 720 × 540 window a 180-unit sidebar, a compact selector below 520, and a single scrolling body. A strategy has an immediate, visible effect. | Keep this window intact. Borrow its hierarchy, selected state and predictable transition to compact navigation. |
| /st and Today | [Report.lua](../SellThat/UI/Report.lua) builds Today reviews, overview cards, a stepper and per-row actions. Different pages expose different combinations. Repeated entry points make the next click harder to predict. | Give Today the plan. Give each report page its own primary action. Keep an explicit route back. |
| Sell | A row can disclose a chart, evidence, controls and a trading action. Expansion moves later rows. | Keep item, quantity, disposition and projected gain visible. Try a stable inspector for rapid comparison. Restore selection by stack identity after handoff. Recheck the stack. |
| Buy to Resell and Live Changes | A changed price, a verified pick and a speculative estimate imply different levels of confidence. Find opens a search. | Keep the evidence and quantity beside Find. Show changes as previous and current prices. Keep speculative and recovery cases out of verified picks. |
| Buy to Vendor | AH purchases and limited-stock NPC purchases start in different places. | Label the direction before showing a price. Retain both routes and their own cost sources. The sample demonstrates AH to vendor only. |
| Finance | Cash, open inventory, projected return and collected gold have different time bases. | Lead with realized net and period. Compare matching closed lots. State why a rate is unknown. Keep character and date filters local to Finance. |
| Auction house | [AHTab.lua](../SellThat/UI/AHTab.lua) mounts the shared report. [SellBar.lua](../SellThat/UI/SellBar.lua) can add a next stack, scan reminder and fallback launcher. Multiple actions can compete with Auctionator. | Use one main action per visible surface. Preserve the optional bar setting, host tabs and fallback launcher. Stage or search, then let the player confirm in Auctionator. |

## Recommendation adopted

Start with Field guide navigation and Today. Use Market ledger’s inspector at wide widths and stack it below the selection when narrow. Use its optional bar for repeat sales in Selling. After a confirmed post, review the next eligible stack. Keep the reason first. Use One at a time for players who prefer a short queue. Its tradeoff is the extra navigation needed to compare alternatives.

The sample isolates the decisions above. It omits live queries, monitoring, full filtering, exports, the complete ledger, real item artwork and settings editing. Retain existing functions in implementation. Test row recycling, displaced selections, long translations, empty bags, absent prices and host conflicts in both game clients.

Reference patterns checked include Blizzard Classic Era’s AuctionFrameTab_OnClick, Forever’s AddNamedTab usage in FriendsFrame, and Baganator’s scrolling category order list. Keep feature detection and the existing Widgets list fallback. A named tab on FriendsFrame does not prove availability on the auction house.

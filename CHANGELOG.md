# Changelog

## 1.2.0

- New: **Bait listings.** SellThat skips 1 or 2 very cheap items when it suggests a price. Run Quick Scan first.
- New: **Self-Found characters.** Auction House features pause for them. Junk sales still work. Your setting stays.
- New: **Sell All Junk warning.** On WoW Forever, SellThat warns when the game's own button will sell held stacks.
- New: **Notices.** Two messages now show as notices. Change their place and look in Settings > Appearance.
- Changed: **Quick Scan.** It checks the purchases on the open Buy page first and shows each result at once.
- Fixed: **Buy after a scan.** Before, Buy to Vendor could block Buy for about 30 seconds. Now deals show first.
- Fixed: **Companion folder.** Before, it could write prices to a folder without SellThat. Now it stops and explains.

## 1.1.0

- New: **Theme tab.** Settings > Appearance now has the theme, colors, opacity and size in one place.
- New: **Shared theme.** You can use one theme for all compatible addons. With the standard look, SellThat follows it. Your own look stays.
- New: **Black theme.** Choose Black to make all windows black.
- New: **Items held by other addons.** Another addon can stop a sale. SellThat shows its name and reason.
- Changed: **Settings pages.** All pages have the same layout, and short number ranges have sliders.
- Changed: **Display settings.** The minimap button, bag marks and tooltip settings are now on Home.
- Changed: **All windows follow your look.** Settings, the log and questions now use your size, color and opacity.
- Changed: **Commands.** `/st help` shows a list, and a wrong value shows the values that fit.
- Changed: **Clear recording.** `/st log clear` always asks and says when the recording is cleared.
- Changed: **Size.** The report, Settings, the log and questions can be from 25% to 250%. The vendor window keeps its size.
- Changed: **Default opacity.** New players and reset profiles start at 100% background opacity.
- Changed: **Your look.** Your theme, colors, opacity and size stay saved after the update.
- Changed: **Settings icon.** The report window now has it in the title bar, next to Close.
- Changed: **Window icons.** The settings, close, clear and arrow icons now look the same in all windows.
- Changed: **Text opacity.** The slider now starts at 20%. A lower saved value stays until you move the slider.
- Fixed: **Minimap tooltip.** Before, it started with the scan time. Now it starts with the name SellThat.

## 1.0.2

- New: **Themes.** Choose one of five color themes in Settings > Appearance. Open windows change at once.
- Changed: **Default colors.** All windows now use the dark gray LibThatThat colors in place of black.
- Changed: **Surface color.** Your own color stays. Pure black changes to the theme color once.

## 1.0.1

- Changed: **Trade goods.** White trade goods are no longer Junk, even when auctions pay less than a merchant.
- Changed: **Profitable.** It shows materials only when you bought them to sell to a vendor.
- Fixed: **Ammo, reagents and profession items.** Before, SellThat could sell them at a merchant. Now they stay in Held.
- Fixed: **Sell All.** Before, it included ammo and materials. Now you sell each stack with its own click.

## 1.0.0

- New: **First stable release.** It has the same features as 0.41.0.

## 0.41.0

- New: **Background refresh.** The Companion can refresh prices with its window closed. You turn it on and choose how often.
- New: **SellThat logo.** The Companion shows it on macOS, Windows and Linux.
- Changed: **Companion window.** The old auto-sync, Minimize and Quit are gone. Background refresh replaces them.
- Changed: **One sync at a time.** A second sync stops with a message.
- Fixed: **Game drive not connected.** Before, a sync could write prices to a wrong folder. Now it stops first.

## 0.40.0

- New: **Data source plugins.** The Companion reads auction prices through a plugin that you choose. You allow its web hosts first.
- New: **Protection of data sources.** The Companion waits between requests and syncs. It stops when a source is busy.
- Changed: **Companion window.** It shows your data source, its credit and the time of the next sync.
- Changed: **Analysis commands.** Commands that read live prices now count as a sync.
- Removed: **The built-in data source.** A sync now needs a plugin. Prices already in the game stay.

## 0.39.3

- Removed: **An integration page without a function.** It named a price addon that SellThat never read.

## 0.39.2

- Changed: **Menus and questions.** They now use your window color. Before, they were gray on black windows.
- Changed: **LibThatThat 1.0.20.** SellThat now shares windows and focus with other addons that use a recent copy.

## 0.39.1

- Fixed: **Valuable white items.** SellThat could auto-sell them to a merchant for copper. Held now keeps them.
- Fixed: **Trade goods.** One cheap listing could mark them worthless. SellThat now needs prices from two days.
- Fixed: **Old supply counts.** Old Companion counts hid or sized Buy items. SellThat now ignores them.
- Fixed: **Relist risk.** SellThat guessed a sale chance without a listed count. It now shows none.
- Fixed: **Gray gear.** A slow appearance check marked the sale Check. SellThat now asks once more.
- Fixed: **Classic Era.** Held told you to sync the Companion, which has no Classic Era prices.

## 0.39.0

- Changed: **Companion data.** The Companion now uses one data source. It has no Classic Era data.
- Changed: **Supply count.** With Companion data, Buy can show fewer items. It hides items with an unknown listed count.
- Changed: **To see them.** Turn off **Require market supply count** under Advanced.
- Fixed: **Require market supply count.** This option was on but hid nothing.
- Fixed: **Lost prices.** A failed Companion sync could replace your prices with an empty file.
- Fixed: **Settings summary.** It asked for a full scan when SellThat could not find Auctionator.

## 0.38.0

- New: **Next step.** Expand a held stack to see what to do next.
- New: **Missing Auctionator.** SellThat now says when it cannot find Auctionator.
- Changed: **High price.** Held shows the earlier auction high and its age.
- Changed: **Price days.** Held shows the price days seen and the days needed.
- Changed: **Cost.** Held shows a missing cost and no gain as two reasons.
- Changed: **Vendor history.** SellThat keeps it at least as long as your price days.
- Fixed: **Empty Profitable.** A short Vendor history hid every profitable stack without a warning.
- Fixed: **Status.** `/st status` asked for a full scan when your prices were from today.
- Fixed: **Status with KeepThat.** `/st status` did not say that KeepThat held your merchant sales.
- Fixed: **Empty log.** `/st log clear` asked you to confirm when the log was empty.

## 0.37.0

- New: **Gray gear.** Gray weapons and armor now sell as Junk. SellThat keeps appearances you have not collected.
- New: **Trade goods.** White trade goods sell when auctions pay no more for them than a merchant.
- New: **Check.** SellThat marks sales that rest on a judgment. Use Buyback to undo one.
- Changed: **White items.** This option is on for new profiles. Your saved choice stays.
- Changed: **Held.** Each stack now says why it is held.
- Fixed: **Tools.** With white gear on, SellThat could auto-sell a Mining Pick or Fishing Pole.
- Fixed: **Old prices.** Old auction prices kept Junk in Held.
- Fixed: **Long searches.** Items with many auctions showed Item data unavailable and could not sell.
- Fixed: **Appearances.** Gray gear without an appearance stayed locked.
- Fixed: **Price dips.** A price dip locked the stack. You can now sell it from Held.
- Fixed: **Late item data.** Junk waited for your next merchant visit. It now sells on this one.

## 0.36.2

- Fixed: **Settings** now uses solid black. The background used the report color and opacity.

## 0.36.1

- Changed: **About.** Compare active and embedded libraries at a glance. Find chat commands on the CLI tab.
- Changed: **Advanced.** Recording, Debug report and Clear each explain their action.

## 0.36.0

- New: **Debug.** Pause recording, show the report or clear recorded entries in Advanced.
- Changed: **Windows.** Separate inspection details and alternate table row colors.
- Changed: **Settings.** Open Held when Profitable is empty and hide unavailable Junk.
- Changed: **Close.** Use the shared slate button with a crimson hover.

## 0.35.2

- Switch merchant queues with tabs. Switching only changes the list. Today separates the three trading choices, and Settings opens providers directly.
- Changed: **Reports.** Gains and losses have distinct colors again. Settings group related controls under quieter headings.
- Fixed: **Settings header** showed an unlabeled profile name. It now shows the profile below the addon name.
- Fixed: **Strategies** could require more price days than the lookback allowed. Confirm a longer lookback before applying them.
- Fixed: **Outside price data** could show old prices as available. SellThat now shows their age.
- Fixed: **KeepThat** could suggest that merchant sales were available when the integration was off.
- Fixed: **Restore all** changed every ignored item immediately. You can now review the count and cancel.
- Fixed: **CheckThat** could show active reporting after a failure. SellThat now shows the failure.
- Fixed: **Finance filters** and **Junk protection** stretched across wide windows. They now stay compact.

## 0.35.1

- Fixed: **Report navigation** changed row heights when summaries wrapped. Each destination now stays in place.
- Fixed: **Settings** repeated page titles and some descriptions. Short fields now leave more room for instructions.
- Fixed: **About** used a full-width log button. Select **Open log** beside the description.
- Fixed: **Log history** left unused space below short lists. The text area now fills the window below search.

## 0.35.0

- New: **Item details** open beside wide lists or over compact lists. Select Back to return to the item.
- Changed: **Settings** lets you retry a page that failed without losing saved preferences.
- Changed: **Merchant** keeps the sale controls visible while you scroll.
- Changed: **Finance** lets you select days without records to see why totals are missing.
- Fixed: **Background opacity** no longer fades focus rings or selected items.
- Fixed: **Search** and chat keep keyboard control until you select a report row.

## 0.34.0

- New: **Log history** lets you select text and copy filtered events with sensitive details hidden.
- New: **Scan progress** shows how many items SellThat checked.
- Changed: **Finance** shows coin icons and restores your place in daily values when you select Back.
- Changed: **Profiles** uses one confirmation for each switch, reset, copy or deletion.
- Changed: **Save current as profile** moved to Advanced.
- Changed: **Settings** lets you edit gold, silver and copper separately and undo each change.
- Changed: **Merchant** explains when KeepThat protects an item.
- Changed: **Junk** replaces Gray in item labels.
- Fixed: **Delete profile** could remove settings another character still used.
- Fixed: **Log previews** could blend into windows behind them.
- Fixed: **CheckThat** could appear in both Advanced and Integrations.
- Removed: **Recheck** from the vendor window. SellThat still checks each stack before sale.

## 0.33.2

- Changed: **Junk** can include collected gear with little auction evidence when you enable appearance gear.
- Fixed: **Junk** could hold ordinary items on Forever because SellThat checked them for appearances.

## 0.33.1

- Fixed: **Report navigation** could ignore clicks after the report moved into the auction house.

## 0.33.0

- Fixed: **Auction staging** could try to use an item when the sell tab failed to open.
- Fixed: **Mail collection** could count an unpaid invoice when another message disappeared.
- Fixed: **Returned auctions** could leave stock reserved and omit lost deposits.
- Fixed: **Posting** could count a failed auction or miss a second identical listing.
- Fixed: **Vendor sales** could lose profit when bag and gold updates arrived separately.
- Fixed: **Opportunity rows** could ignore text opacity after a color change.

## 0.32.0

- New: **Junk** can include white miscellaneous items and collected appearance gear. Both options start off.
- New: **Sold** labels direct bag sales as Player and addon sales as SellThat.
- New: **Sold** compares vendor proceeds with estimated auction payouts after fees for each stack and the visit.
- Changed: **Junk** replaces Gray and protects items with consistent auction prices and enough listings across several days.
- Fixed: **Quest protection** could allow a sale when the game did not return quest status.

## 0.31.1

- Changed: **Home** shows Strategy directly below the Vendors and Auction House switches.
- Changed: **Vendors** and **Auction House** have separate settings pages.
- Changed: **Appearance** includes the minimap button, bag marks and tooltip settings.
- Changed: Expand **Gray item protection** under Vendors to edit the limits.

## 0.31.0

- New: **Quick Scan** checks unbound bag items before the priority list. It checks each item once.
- Changed: **Scan reminders** now default to four hours. Existing 24-hour settings change to four hours once.
- Fixed: **Scan reminders** disappeared from the Auction House when you hid the sell bar.

## 0.30.1

- Changed: **Buy to Vendor** shows profit per item and for one purchase of up to 20 items.
- Fixed: **Vendor recommendations** previously combined separate auctions into one purchase.
- Fixed: The **SellThat icon** was missing from the AddOns list.

## 0.30.0

- New: **Finance** shows daily results and source details. Select Back to return to your comparison.
- New: **Settings** lets you edit gold, silver and copper together and undo the whole change.
- New: **Log search** filters visible entries. Copied snapshots include the full log.
- Changed: **Finance** keeps the main navigation and uses one row for Both, Vendors and Auction House.
- Changed: **Gray** opens first when automatic sales are off, even if the list is empty.
- Changed: **Sold** opens after confirmed automatic sales when the ledger is on.
- Fixed: **Merchant tabs** could skip the selected tab when you reopened the companion during a visit.
- Fixed: **Dropdowns** showed an empty square instead of an arrow on some clients.
- Fixed: **Finance** showed two scrollbars when all rows fit.

## 0.29.0

- New: Turn **Vendors** and **Auction House** on or off separately for each profile.
- New: Keep **Auctionator** and **Companion** prices for vendor checks when Auction House is off.
- New: **Finance** compares vendor and auction receipts, spending and daily net gold.
- Changed: **Finance** starts with both sources in the standalone window and auctions at the auction house.
- Changed: The **standalone window** opens narrower and keeps its height.
- Changed: **Profitable** can use today's Companion price when Auctionator has no current price.
- Changed: **/st** opens Settings when Auction House is off.
- Fixed: Auction listings alone blocked **grey auto-sales**. SellThat now checks confirmed sales and holds grey equipment.
- Fixed: **Finance** showed “unknown” after vendor sales when you had no matched flips.

## 0.28.0

- New: The **Sold** tab lists each confirmed sale and the total for your merchant visit.
- New: **Chat receipts** show each stack sold and the total for each batch of grey items.
- New: Turn off Profitable, Held, Sold or chat receipts separately.
- New: **Held** explains that you can still sell protected items directly from your bags.
- Changed: **Auto-sell greys** works with the SellThat window off.
- Changed: Any recorded auction price sends a grey item to Held.
- Fixed: **Auto-sell greys** previously skipped unprotected junk without auction prices.
- Fixed: The **vendor shortcut** previously reported sales before the merchant paid you.

## 0.27.0

- New: The **vendor window** groups bag items into Greys, Profitable and Held.
- New: Compare merchant offers with auction prices and recent price history.
- New: Turn on automatic sales of unprotected grey items that pass the price checks.
- New: Sell one stack or confirm a sale of all unlocked stacks in a group.
- New: Switch between companion windows when they cannot fit beside the merchant.

## 0.26.0

- New: **Run full scan** starts Auctionator with one click on the SellThat tab.
- New: The scan bar shows progress and closes five seconds after a successful scan.
- Changed: The standalone window shows a compact reminder when a full scan is due.

## 0.25.0

- New: **Today** compares three trading cards and highlights the next available action.
- New: **Trading funds** show your gold, budget, held costs and seven-day flip result below the cards.
- Changed: **Today** stacks the cards in narrow windows.
- Changed: **See why** opens the list for a task with no picks.

## 0.24.1

- Fixed: **Today** placed review buttons too far from their tasks in large windows.
- Fixed: **Today** showed a projection label without the next item and amount.
- Fixed: **Item details** could cut off wrapped text at the auction house.

## 0.24.0

- New: **Copy snapshot** keeps the log text while new messages arrive.
- New: **About** shows the installed and active library versions.
- New: **Report position** lets you lock or center the window for each profile.
- Changed: **Price history** shows the lowest and highest recorded prices beside the trend.
- Changed: **New profiles** use a black background at 80% opacity.
- Fixed: **Settings** could show controls from the previous page.

## 0.23.0

- New: **Item details** show the reason first and keep the list in place.
- New: **SellThat** shows the next eligible stack after you confirm a post.
- Changed: **/st** opens Today with a reason for each task.
- Changed: **Report pages** share a sidebar in the window and at the auction house.
- Changed: **New profiles** show the compact sell bar at the auction house.

## 0.22.3

- Fixed: **Loot income** could appear under Other when the game reported coins after the loot window closed.

## 0.22.2

- Changed: **CheckThat** can now check auction payments and gold changes in a separate game test.

## 0.22.1

- Changed: **Automated tests now check trading results and both game clients before release.**

## 0.22.0

- New: **Finance flags missing stock, uncertain purchases and small samples.**
- Changed: Follow-up checks exclude incomplete results and your own listings.
- Fixed: A pick could stay active after more units appeared at the same price.
- Fixed: Test runs could trigger automatic shopping lists and count toward trading time.

## 0.21.0

- New: **Finance compares projected profit with collected gold for each strategy.**
- New: Use `/st history` to review purchases, reposts and price checks.

## 0.20.0

- New: **Live Changes shows recent price changes and trading opportunities.**
- New: Quick Scan and list refreshes show progress.
- Changed: Buy to Resell separates supported picks from trades that need a price increase.
- Fixed: Historical prices could hide a loss after auction fees and deposit costs.
- Fixed: Lists could disappear several times during a refresh.
- Removed: The report header no longer shows the separate Scan button.

## 0.19.0

- New: **Quick Scan button.** Click **Quick Scan** (or run `/st quickscan`) at the auction house to refresh live prices for your top 30 hot items.
- New: **Dynamic Top-30 Hot Watchlist.** Quick Scan automatically picks pinned items, owned flips, and highest RoC/day deals on Classic Era and WoW Forever.

## 0.18.0

- New: **Dedicated Buy to Vendor tab.** Open **3. Buy to Vendor** right on the top overview bar to see every profitable AH-to-vendor item and limited-stock **NPC -> AH** recipes.
- New: **On-demand vendor price learner.** Click **Learn vendor prices** (or run `/st learnvendor`) to safely learn exact live client sell prices for all scanned AH items, cheapest first.
- New: **Sort selector on all reports.** Sort Sell, Buy to Resell, and Buy to Vendor by Profit (default), Margin, Price, Name, or RoC/Risk.
- New: **Live AH availability checks and Gone hiding.** Buy to Resell and Buy to Vendor verify live listings on WoW Forever and persist sold-out or repriced items as hidden for the day.
- New: **Loud unverified-demand cap.** Market flips without sales velocity now display a prominent `UNVERIFIED DEMAND (MAX 1)` warning badge and cap buys to 1 unit.
- New: **Auto-ignore losing items.** Items with 3+ closed postings and negative realized return are automatically filtered out of market buys.
- New: **Companion analytics CLI.** Run `radar`, `backtest`, `shuffles`, `arbitrage`, `seasonality`, and `reset` directly from `sellthat-companion`.
- Changed: **All profitable vendor flips included.** Buy to Vendor now includes every item from 1c profit upward, including dual-route market flips, using your full carried gold.
- Changed: **Cleaner Buy to Resell tab.** Buy to Resell focuses strictly on market flips, enforces a 20% single-item position cap minus held lots, ranks on post-burn net profit, and makes rising-trend flips opt-in.
- Changed: **Reset-aware posting hints.** Sell posting hints now follow confirmed order-book resets above an old trend while keeping profit projections capped.
- Changed: **Anti-churn smart cancels.** Cancel-scan now ignores tiny or 1-unit undercuts, caps cancels per item per day, and counts prior deposit burn.
- Changed: **Simplified Companion GUI.** Companion now asks only for your `Interface/AddOns` folder and handles macOS FUSE/network mounts cleanly.
- Fixed: **Zero market flips without Companion.** Before, `requireSupply = true` blocked every market flip when `SellThat_Data` was absent; SellThat now enforces it only when supply data is active.
- Fixed: **Overstated static vendor sell prices.** Before, Malachite and other gems used overstated static vendor prices; SellThat now fixes those values, learns live client sell prices, and always prefers the live game value.
- Fixed: **Fake Forever bid snipes and commodity counts.** Before, WoW Forever browse rows fabricated short bid snipes and counted price tiers as quantity; SellThat now leaves unobserved fields unknown and sums real tier units.
- Fixed: **Bait wall bypass and unobserved momentum targets.** Before, bait flags skipped order-book wall checks and rising flips projected prices above all history; both now enforce real depth and observed ceilings.

## 0.17.0

- New: **Vendor flips Buy mode.** Filter Buy to Resell to instant below-vendor deals and write them to `SellThat: Vendor`.
- New: **Zero-risk vendor flip qualification.** Below-vendor deals now qualify from 1s profit without market margin limits and rank first.
- New: **Merchant vendor-sell queue.** Press your action macro at a vendor to sell tagged AH-to-vendor flips one stack per click.
- New: **AH-to-vendor profit tracking.** Finance now records and displays realized net profit when you vendor tagged flip lots.
- New: **Pinned niche watchlist.** Pin up to 20 familiar items from the report or `/st watch` and export them to `SellThat: Watchlist`.
- New: **No-cancel-scan queue mode.** Run `/st set skipcancels on` to skip auction cancels in your one-button daily routine.
- Changed: **Zone-grouped NPC restock.** `/st npc` now skips recipes you already hold and groups restock runs by zone.
- Changed: **Expanded vendor sell prices.** Added verified cloth bolts, stones, and hides, plus live session caching for seen items.

## 0.16.1

- Changed: **Faster scan sweeps and search.** Buy search and scan filtering no longer load uncached item data during typing.
- Fixed: **Settings and chart redraw lag.** Before, Settings created new frames on every click and charts redrew without size changes.
- Fixed: **WoW Forever multi-item posts and commodity cancels.** Before, multi-item posts booked one stack and commodity cancels used unit buyouts.
- Fixed: **Localized summary error.** Before, an unescaped percent sign in the Sell summary caused a Lua format error.
- Fixed: **Companion sync memory spikes and GUI freeze.** Before, large date gaps used high memory and Finance export blocked the window.

## 0.16.0

- New: **Realm net worth and cross-character inventory.** Finance and `/st portfolio` now track liquid gold, active auctions, and alt inventory across characters on your realm.
- New: **Market-reset feasibility calculator.** SellThat and Companion now compute reset cost, break-even units, and competitor wall risk before resetting a market.
- New: **Seasonality timing hints.** Companion now detects four-week intraday price cycles and shows optional peak-hour timing hints in item details.
- New: **Companion background mode.** Keep SellThat Companion running in the background when closed, or launch it minimized with `--background`.

## 0.15.0

- New: **Instant below-vendor flip detection.** Scan sweeps now use static vendor sell prices to flag below-vendor auctions without waiting for item cache.
- New: **Limited-stock NPC vendor arbitrage.** Type `/st npc` to list limited-stock vendor recipes that sell on the auction house for a net profit.

## 0.14.0

- New: **Finance performance leaderboard.** Finance now lists your top 10 daily-return items and capital traps with hold time, win rate, and lost deposits.
- New: **One-click ignore on capital traps.** Click `Ignore` on any losing item in Finance to hide it from Sell and Buy lists.

## 0.13.0

- New: **Rising-trend momentum buys.** Buy to Resell now detects steadily rising, high-velocity items with tight supply (under 3 days listed) and tags them with `Rising +XX%` and `Speculative`.
- New: **Buy strategy filter.** Switch the Buy tab between `All flips`, `Dips only`, and `Rising only` to focus your buying budget on either strategy.
- Changed: **Larger proportional standalone window.** `/st` outside the auction house now opens centered at about 50% of your screen area instead of a small fixed box.
- Fixed: **Expanded row collapse.** Before, clicking an already-expanded row could leave its highlight or height stuck open instead of collapsing cleanly.

## 0.12.0

- New: **Separate Companion data addon.** Companion now writes to a sibling `SellThat_Data` addon so SellThat updates never erase synced market data.
- New: **Order-book Buy and Sell protection.** Buy to Resell caps projected resale at the lowest-15% average price and blocks thick bottom walls; Sell avoids undercutting 1-unit bait listings.
- New: **Multi-select item quality filter.** Filter Sell and Buy reports by any combination of Poor, Common, Uncommon, Rare, and Epic items.
- Changed: **Margin-driven Buy cap and batch sizing.** Fast items (1+/day) now use your return goal plus a 5% buffer instead of a fixed 70% cap, evaluate profit on executable batch sizes, and allow 35–50% spread items (5+/day, 7+ days) priced at their 25th-percentile resale.
- Changed: **Market Buys require known supply.** Buy to Resell now hides market flips when listed quantity is unknown unless you opt out with `/st set requireSupply false`.
- Fixed: **Scan crash on gold-cap listings.** Before, a listing above 214,748g caused an integer overflow error and stopped the scan sweep.

## 0.11.0

- New: **Live AH supply capture.** Reads listed quantities while you browse the AH on WoW Forever without extra queries.
- New: **Recent floor guard.** Buy to Resell rejects buys at or above a price the market listed in the last 7 days.
- Changed: **Stricter falling-market guard.** Detects 3-day price slides (5%+ step down, then lower and under 80% of trend).
- Changed: **Honest confidence caps.** Fewer than 7 price days cannot score High, and unknown stock or sale speed caps Buy confidence at Low.
- Fixed: **Crashing items recommended as High-confidence Buys.** Before, missing Companion data went unnoticed after updates and falling items with heavy stock could still qualify.

## 0.10.0

- New: **Scrollable log window.** `/st log` now opens a copyable log window instead of printing lines to chat.
- New: **Supply-wall protection.** Buy to Resell now avoids heavy supply walls (10+ listed without high speed) and shows market listed counts on Buy rows.
- Changed: **Auto-created action macro.** `/st macro` now creates or updates the `SellThat` macro and places it on your cursor.
- Fixed: **Window overlap and blending.** Before, `/st` and Settings shared the same frame layer and blended together.
- Fixed: **Outside data clock skew.** Before, a Companion sync near UTC midnight could be skipped as a future day.

## 0.9.0

- New: **Cross-faction neutral AH arbitrage.** Added `Rules.NeutralArb` and Companion cross-faction spread detection after 15% neutral and 5% destination cuts.
- New: **Classic Era stack-size arbitrage.** Companion now detects repackaging flips between single units and clean 5, 10, and 20 stacks.
- New: **Deterministic conversion shuffles.** Companion now evaluates Cloth-to-Bolt, Ore-to-Bar, and Essence split/combine spreads after fees.
- New: **90-day strategy backtester.** Companion now replays historical market data against SellThat's exact conservative rules.

## 0.8.0

- New: **Position sizing and concentration cap.** `Rules.PositionSize` caps single-item spend and limits purchases by market liquidity.
- New: **Live sniper and bid-snipe engine.** Evaluates incoming buyout deals and ending-soon bids against trend, regime, and anti-bait checks.
- New: **Companion order-book depth and deal radar.** SellThat Companion now computes VWAP-15, +20% depth, anti-bait flags, and live deal alerts.

## 0.7.0

- New: **One-button action queue.** Bind `/click SellThatActionBtn` (`/st macro`) to run one mail, cancel, sell, or buy step per input.
- New: **Profit-aware smart cancel.** Type `/st cancel` or use the action button to cancel only undercuts that beat deposit costs.
- New: **Auto-filled suggested price.** Staging an item now fills SellThat's suggested price when the selling box is open.
- New: **Express mailbox sweep.** Clicking the action button at a mailbox collects auction sales, purchases, and expired items one by one.

## 0.6.0

- New: **Companion market speed.** Buy to Resell now reads daily sale speed and listed count from SellThat Companion data.
- New: **Velocity ranking.** Buy plans and lists now rank faster-selling flips ahead of slower high-margin items.
- New: **Falling-market guard.** Buy to Resell now hides items after three straight days below 80% of their usual price.
- New: **Deposit-burn protection.** Buy to Resell now hides items whose expected relist deposit loss exceeds projected profit.

## 0.5.0

- New: **Localization packs.** SellThat now includes full German, French, Spanish, Russian, and Simplified Chinese translations.

## 0.4.1

- Changed: **Buy budget note.** When no flip fits your budget, SellThat now shows the cheapest qualifying flip price and exact copper under 1s.

## 0.4.0

- New: **Search and category filter.** Filter Sell and Buy lists by item name or category, and clear filters with one click.
- New: **Per-item ignore list.** Hide unwanted items from Sell and Buy reports, and restore them under Settings → Ignored items.
- New: **Trend range and item ledger history.** Switch expanded item charts between 7, 14, 30, and 90 days, and view your past sales for that item.

## 0.3.2

- New: **Multi-market outside prices.** SellThat Companion can sync several realms and factions into one file, and SellThat picks your current market.
- New: **Finance spreadsheet export.** SellThat Companion exports your realized ledger and daily gold history to CSV or TSV files.
- New: **Scheduled companion auto-sync.** Run SellThat Companion on an automatic schedule in the GUI or with the headless watch command.

## 0.3.1

- New: **Inline item expansion.** Click any item row to expand its price-zone chart and profit details inline.
- New: **Save current as profile.** Snapshot your active settings into a named profile or toggle per-character settings under Settings → Profiles.
- Changed: **Shared overview navigation.** The three overview cards replace the old top tab buttons and stay visible on Finance.
- Fixed: **External AH sell bar after upgrade.** Before, upgraded accounts kept the old bottom sell bar turned on.
- Fixed: **Sell button staging on WoW Forever.** Before, clicking Sell on the SellThat tab did not stage items in the auction house.
- Fixed: **Duplicate Write shopping list button.** Before, Buy to Resell showed a second Write shopping list button below the budget meter.
- Fixed: **First-row column alignment.** Before, the top item row could misalign after resizing the window.

## 0.3.0

- New: **Gold Overview banner.** Three summary cards show bag profits, flip profits, and 7-day realized gold.
- New: **Guided staging stepper.** Click Stage next to send your next ready bag stack to Auctionator.
- New: **Hold group for dipped items.** Items below 85% of their usual price appear in a Hold group.
- New: **Visual budget meter.** The Buy page shows a budget bar beside the Write shopping list button.
- New: **Price-zone chart.** The item detail pane shows the trend line and shaded buy or hold zones.
- New: **Inline scan reminder banner.** Stale or missing scans show a dismissible banner with an Open scan tab button.
- Changed: **Vendor summary group.** Items that pay more at a vendor show total coins saved after auction fees.
- Changed: **Tab-only auction house default.** SellThat opens inside its auction house tab without an extra external sell bar.

## 0.2.0

- New: **Gold by source.** Finance shows your gold changes by source, with daily charts and gap markers.
- New: **Settings window.** Pick Starter, Balanced, or Strict preset cards and undo your last change right away.
- New: **Integration switches.** Turn KeepThat, CheckThat, Auctionator staging, the auction tab, or scan reminders on and off.
- New: **Per-realm price history.** Each realm and faction keeps its own market prices and scan record.
- Changed: **Strategy presets.** New accounts start on Starter with three price days and a 5% buying limit.
- Changed: **Return goal display.** Below-goal rows now show percent gain instead of coins per gold.
- Fixed: **False vendor profits.** Before, SellThat used Auctionator merchant buy prices and showed huge fake profits.
- Fixed: **Zero gold on logout.** Before, logging out on WoW Forever recorded your whole balance as a loss.
- Fixed: **Duplicate price days.** Before, one Auctionator scan could count as two days of price history.
- Fixed: **Bid-won auction matching.** Before, an auction posted with a buyout did not match when won by bid.

## 0.1.0

- New: **First build**, promoted from prototype p12 (finance-first). See docs/prototype-scores.md.
- Changed: **Price of items you just bought.** A price from before your purchase is ignored. The trend sets the value, with a badge.
- Fixed: **Stutter after a full Auctionator scan.** Before, the game stuttered and the list redrew about once a second for minutes.

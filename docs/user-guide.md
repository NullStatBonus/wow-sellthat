# SellThat User Guide

This guide covers day-to-day use of **SellThat** and **SellThat Companion** on **World of Warcraft Classic Era** (`11509`) and **World of Warcraft Forever** (`16001`).

**Classic Era:** the Companion has no Classic Era price data, because data source plugins cover WoW Forever only. Use Auctionator scans for prices. The parts of this guide about Companion prices apply to WoW Forever. The finance export works on both clients.

## 1. Choosing Your Mode and Finding SellThat

SellThat has two independent feature groups in `/st settings` under **Home** — **Vendors** and **Auction House**. Both start **on** by default, and both can share **Auctionator**, **SellThat Companion**, and **KeepThat**.

Open `/st settings about` to compare embedded and active library versions. The **CLI** tab lists chat commands. Under **Advanced**, use **Recording** to capture a problem, **Debug report** to copy a summary and **Clear** to discard recorded events after confirmation. Select **Debug** in Advanced to reach these controls.

### Independent Mode Switches

- **Vendors (`vendorsEnabled`, default on)** — Controls the merchant review side window, automatic Junk sales, vendor receipts, and the merchant step in the Action Queue. Turning **Vendors** off immediately closes any open merchant review, stops pending automatic Junk sales, hides the **Sell to vendor** settings section while preserving your saved vendor preferences, and leaves all **Auction House** features running.
- **Auction House (`auctionsEnabled`, default on)** — Controls the standalone report window, the Auction House tab, the compact sell bar, strategy presets, scan sweeps, reminders, and trading slash commands. Turning **Auction House** off hides all trading UI and reminders, routes `/st` and minimap clicks directly to **Settings**, and replies to trading commands (`scan`, `quickscan`, `qs`, `list`, `watch`, `unwatch`, `cancel`, `npc`, `portfolio`, `snipe`, `learnvendor`, `history`, `bought`) with a note to re-enable Auction House in `/st settings`.
- **What stays active when Auction House is off** — Auctionator scan updates still refresh bag-item prices, `SellThat_Data` from Companion still provides price history and current quotes, bag history and rebound locks stay preserved, and **KeepThat** stays active so your merchant checks keep full protection.

Use **Home** to switch features on or off, choose a strategy and preview your results. Open a page directly with these commands.

| Command | Settings |
|---|---|
| `/st settings vendors` | Merchant window, automatic Junk sales, receipts, tabs and sale confirmation. Under **Sale protection**, expand **Junk protection** to adjust the thresholds. |
| `/st settings auctions` | Sell bar, Auction House tab, scan reminders, staging and shopping lists |
| `/st settings appearance` | Theme, colors, size and opacity, and the report window |
| `/st settings advanced` | Buying rules and scan options |
| `/st settings ignored` | Restore one item or confirm the account-wide count before restoring all. No items are sold. |
| `/st settings integrations` | Open Auctionator. Choose any provider under **Integrations** to see its status and settings. |
| `/st profiles`, `/st settings profiles` | Choose account or character scope. Create, switch, copy, reset or delete a profile. |
| `/st settings about` | Check addon and library versions. |

**Strategy and price history.** Strict needs seven days of prices. If your lookback covers three days, select **Extend and apply** to change both settings. **Undo last change** restores both. Cancel keeps the current strategy and lookback. If an older profile requires more days than it allows, SellThat extends the lookback when you load that profile.

**Integrations.** If **Outside price data** shows **Stale**, check the age, run SellThat Companion and type `/reload`. **CheckThat** reports only when the integration is active and can send diagnostics.

Gold, silver and copper icons identify amounts. In Settings, type each amount separately. Silver and copper each accept 0 to 99. An arrow changes only its own field. For example, changing 1 gold, 80 silver and 25 copper to 42 silver keeps the gold and copper. **Undo last change** restores the original amount. Slash commands still accept text such as `1g 42s 25c`.

Use `/st status` to check which features are on and what you can do next. `/st get` lists every setting. A value that does not fit gets a reply with the values that do. You can also toggle either mode from chat.

```text
/st set auctionsenabled off
/st set vendorsenabled on
```

### Opening SellThat in Game

- **Merchant side window** — Opens beside the game merchant frame whenever **Vendors** and **Show at merchants** are enabled.
- **Minimap button** — Left-click toggles the report window (or opens Settings when Auction House is off). Right-click opens Settings. Shift-click sweeps prices when Auction House is on. Drag moves the button around the minimap ring.
- **Blizzard Addon Compartment** — Available in the minimap addon menu on supported clients.
- **Auction House tab** — Click the **SellThat** tab at the Auction House when Auction House mode is on.
- **Slash commands** — Type `/st` or `/sellthat` in chat.

## 2. Vendors Mode (Selling at Merchants)

### Safe Defaults

| Setting | Default | Purpose |
|---|---|---|
| **Vendors** (`vendorsEnabled`) | On | Enables merchant review and sales. Automatic Junk sales have a separate switch. |
| **Show at merchants** (`merchantWindow`) | On | Shows the docked SellThat side window beside the merchant frame |
| **Auto-sell Junk on open** (`autoSellGreys`) | Off | Automatically sells cleared Junk once when a merchant opens |
| **Include gray gear** (`junkGreyGear`) | On | Sells gray weapons and armor. Keeps appearances you have not collected. |
| **Include white items** (`junkWhites`) | On for new profiles | Adds white Miscellaneous → Junk. Ammo, reagents and profession items are always kept. A saved profile keeps its choice. |
| **Include white gear** (`junkGear`) | Off | Sells white weapons and armor when you have the appearance, or the item has none. Tools and ammo are always kept. |
| **Print sales to chat** (`merchantChat`) | On | Prints each confirmed stack and each Junk batch subtotal to chat |
| **Profitable** (`merchantProfit`) | On | Enables the Profitable tab and the one-button vendor shortcut |
| **Held** (`merchantHeld`) | On | Shows price warnings and locked stacks for manual review |
| **Sold ledger** (`merchantLedger`) | On | Lists confirmed sales for the current merchant visit |
| **Confirm Sell All** (`confirmSellAll`) | On | Asks for confirmation before **Sell All** runs |
| **Show visit totals** (`merchantTotals`) | On | Displays confirmed stack count and gold received for the visit |
| **Vendor history (days)** (`merchantDays`) | 14 | Checks 3 to 30 days of auction net history before offering non-Junk items. It must be at least your price days |

### The Four Merchant Tabs

The underline marks the active tab. Counts show stacks available to review. Switching tabs never sells an item.

With auto-sell off, the window opens on **Junk**, even when the list is empty. With auto-sell on, it opens on **Sold** after a confirmed automatic sale, and always when that batch had **Check** sales and Sold is on. Otherwise it opens on **Profitable**, then **Held** if Profitable is off. If Sold is the only enabled tab, it always opens. Your tab choice stays in place for the rest of the visit.

1. **Junk** — Review eligible Junk and the categories you enabled. Eligible Junk requires no minimum scan history.
2. **Profitable** — Lists unprotected non-Junk stacks where the vendor payout beats today's auction net, beats the highest observed auction net over your **Vendor history (days)** window (3 to 30 days, default 14), meets at least 3 price days (or your strategy's `Price days needed` if higher), and earns positive profit above your recorded purchase cost. When recorded purchases cover all units of that item in your bags, SellThat uses the highest recorded unit cost. Select any row to inspect prices, chart history, and click **Keep this visit**. Turning off **Profitable** also disables the one-button vendor shortcut.
3. **Held** — Review price warnings, insufficient history, equipment and protections. Select a row to see one next step. You can sell an unlocked stack manually. SellThat cannot sell locked stacks. Quest items are not listed and never sell. For an earlier higher auction price, the row shows that price and its age.
4. **Sold** — Shows each confirmed stack from this visit, newest first. **Player** means a direct sale outside SellThat. **SellThat** means the addon sent the sale. Hover over a SellThat row to see the method. **Received** shows your actual proceeds. **Buyback** opens the merchant’s buyback tab.

**vs. AH** shows what the vendor paid minus the estimated auction payout after fees, as of the sale. For example, `+12s` means the vendor paid 12s more. `-8s` means an auction could have paid 8s more if the item sold. A dash means the item was bound or lacked reliable prices. Junk needs a consistent market including today. Other items need a current quote and at least three price days. The signed total includes only priced stacks. Hover over it to check coverage. The visit total includes every confirmed sale.

### Junk Background Mode and Safeguards

To auto-sell eligible Junk in the background without opening SellThat's merchant side window, open **Vendors** with `/st settings vendors`, turn **Auto-sell Junk on open** on, and turn **Show at merchants** off.

- Hiding the merchant window disables its tabs and Sold ledger while preserving your saved tab settings. **Print sales to chat** remains independent so you still see what sold.
- **Quest protection** — SellThat skips quest items and quest starters, even before you accept the quest. If the check fails, SellThat blocks the sale. It checks again before every sale, including Sell All.
- **The game's own Sell All Junk (WoW Forever)** — That button sells every gray stack, also the ones that SellThat or KeepThat holds. While the game asks for confirmation, SellThat shows how many held stacks it will sell. Click Cancel to keep them. SellThat never answers the question. Bags that you excluded from the button do not count.
- **Self-Found characters** — They cannot use the auction house, so SellThat pauses its Auction House features for them and ignores auction prices at the merchant. Your saved setting stays for your other characters. KeepThat marks and other protections still apply.
- **Gray gear** — A collected appearance, or no appearance to collect, lets the stack sell. An appearance you have not collected goes to **Held**, where you can sell it yourself. If the game cannot answer, SellThat asks once more. Then the stack sells and SellThat marks it **Check**.
- **White gear** — Needs **Include white gear** and a collected or missing appearance. Otherwise it goes to **Held**.
- **Tools and equipment sets** — SellThat never treats a white tool as Junk: fishing poles, profession tools, items with a Use effect and the tools in its list. An item in an equipment set stays in **Held**.
- **Ammo, reagents and profession items** — SellThat never sells arrows, bullets, thrown weapons, reagents, trade goods, recipes or profession equipment on its own. They stay in **Held** as *Ammo or crafting item*, whatever auctions pay. **Sell All** skips them. Click **Sell** on the row to sell one stack. Two exceptions: gray thrown weapons and gray crafting items are still Junk, and materials from a **Buy to Vendor** purchase can still show in **Profitable**.
- **Valuable white items** — White Miscellaneous junk and white gear stay in **Held** when auctions clearly pay more. The newest price and the middle daily price of the last 7 days, after the auction cut, must beat the merchant by your Junk minimums (500 copper and 20% per item). With several price sources, the lowest newest price counts. Post the item, or click **Sell**.
- **Judged sales** — Sales with an unconfirmed appearance are **Check** sales. They sell last, at most 12 per visit, so **Buyback** holds all of them. The rest stay on **Junk**. With chat and the **Sold** tab both off, they do not sell automatically.
- **Late item data** — If a Junk stack is not ready when the merchant opens, SellThat checks it once more after about a second.
- **Junk protection** — By default, SellThat holds Junk when it matches at least **3 auction sales** across **2 different days** in the **last 14 days**, including today. Each sale must beat the current vendor price by **5s or more per item** after the auction cut. Change all four limits under **Vendors → Junk protection**, even with the merchant window off.
- **What counts** — One stack counts as one sale. SellThat uses the UTC day you collect the sale mail. Only your recorded sales in this market count. If you have no matched receipts, a high asking price alone cannot protect an item. Mark anything you want to keep before opening a merchant.

- **Sustained market activity** — Run **Quick Scan** at the Auction House to build daily history. SellThat keeps one complete result per item, market and UTC day. Repeated scans replace that day. Partial results and searches containing your own auctions do not count. A full scan price or Companion quantity alone cannot establish listing depth.
- **Default thresholds** — In 14 days, at least 5 days and 60% of observed days must qualify. The daily median and at least 3 listings totaling at least 5 units must be within 30% of the median of sufficiently stocked days. To protect Junk, the daily median after fees must exceed the vendor payout by at least 20% and 5s per item. The 5s limit also applies to confirmed sales.
- **Example** — A cloak that vendors for 22 copper and lists for 43 copper earns at most 18 copper extra after a 5% fee. This misses the default 5 silver minimum even though it clears 20%. For an item that vendors for 10 gold, 20% requires 2 gold extra. Set both limits under **Vendors → Junk protection**. Confirmed receipts use the minimum extra per item. Sustained listings must clear both limits.
- **Listing depth** — A single stack of 20 at 500g each does not establish a market. Three stacks totaling 12 units near 35s on six of eight observed days protect an item that vendors for 10s. Without enough observations, ordinary Junk and opted-in collected gear stay eligible unless another protection applies.
- **Failed lookups block auto-sale** — If Auctionator or Companion fails to answer a lookup, SellThat holds the item instead of treating it as unpriced.
- **KeepThat protection** — When **KeepThat** is installed and loaded, it must explicitly clear every item before SellThat allows a merchant sale. Turning off **Enable KeepThat** in SellThat skips the KeepThat check for auctions. Merchant sales stay on hold while KeepThat is loaded. The **Held** tab shows **KeepThat off** for those items. If KeepThat is loaded without the keep check or returns an unknown answer, SellThat marks KeepThat unavailable and locks merchant sales. Without KeepThat installed, SellThat uses its own checks (ignored items, staged items, kept-this-visit items, locked bag slots, and missing item data).
- **Runs once per opening** — Auto-selling Junk hides the Junk tab and runs once when an actual visible merchant frame opens outside combat. Junk items that arrive later during the same visit wait for the next visit.

### Current Companion Fallback for Non-Junk Items

Non-Junk stacks in **Profitable** require a current-day (`age 0`) market price from an active source.

- SellThat checks Auctionator's live price first.
- If Auctionator is missing or its quote is not from today, SellThat checks **SellThat Companion** (`SellThat_Data`) for a quote from today (`age 0`).
- If Companion has a quote from today and enough history days, the stack can qualify for **Profitable**. If today’s saved price and the fallback quote differ, the higher price protects the stack.
- If Companion data is 1 or more days old and Auctionator has no quote from today, the non-Junk stack goes to **Held** as stale (*No current price*).

### Example Merchant Workflows

- **Quick junk cleanup without trading UI** — Turn **Auction House** off, leave **Vendors** on, turn **Auto-sell Junk on open** on, and turn **Show at merchants** off. Visit a merchant and check chat for each confirmed stack and the Junk batch subtotal.
- **Closing AH-to-vendor flips safely** — Keep **Show at merchants** and **Profitable** on. After a fresh Auctionator scan or same-day Companion sync, open a merchant, review the **Profitable** tab, and click **Sell All** (confirming the stack count and total payout) or press your `/click SellThatActionBtn` macro.

### Sale Confirmations, Receipts, and Limitations

- **Pre-sale recheck** — Before every single stack is sold, SellThat verifies that the merchant frame is open and visible, you are out of combat, settings have not changed, and the bag slot still holds the exact same item, link, stack count, unit value, quality, and unlocked status.
- **Verified completion** — After sending a sale request, SellThat waits for the bag slot to empty, total bag count for that item to drop by the exact stack count, and your character's money (`GetMoney`) to increase by the exact expected vendor payout before logging the sale or continuing to the next stack.
- **Interrupted batches** — If a bag changes, a price changes, combat starts, or confirmation times out, SellThat stops the batch, displays a notice, and prints a stopped subtotal covering only the stacks that actually confirmed.
- **Direct bag sales** — Locks apply only inside SellThat. Sales you make directly from bags appear in Sold, including protected items. Only SellThat actions print addon receipts to chat.
- **Visit scope** — Closing the merchant clears the **Sold** ledger and ends any in-progress check or batch. Use the game merchant's **Buyback** tab to recover recently sold items.
- **Individual vs bulk clicks** — Clicking **Sell** on one unlocked row sells that stack immediately (including unlocked warnings in **Held**). Clicking **Sell All** skips tools, ammo, crafting items, equipment set items and appearances you have not collected or the game cannot confirm: sell those one by one. It sells every other unlocked stack in the active tab, including rows scrolled out of view, and asks for confirmation unless **Confirm Sell All** is turned off.
- **Companion window docking** — When another LibThatThat companion shares space beside the merchant frame, SellThat docks or cycles between companion windows without triggering a sale.

## 3. Auction House Mode (Trading and Finance)

### Full Scan Reminder and Today Plan

- **Full scan reminder** — Appears when Auctionator has no recorded full scan or the last scan is older than your reminder interval (default 4 hours). Use `/st set remindhours 4` or **Settings → Auction House** to select 1–720 hours. This also sets the Companion warning interval. Hiding the sell bar keeps the reminder visible. At the Auction House, open the **SellThat** tab and click **Run full scan** once while keeping the Auction House open. You can switch report pages while progress advances. Change **Scan reminder** or **Hours between reminders** under Settings -> Auctionator.
- **Today** — Opens when you type `/st` with Auction House mode on. Use the sidebar (or page selector in narrow windows) to switch pages. Today compares three cards — bag sales, vendor deals, and resales — highlights the next action with a gold border, shows **Queue** totals alongside **Projected** single-stack gain, and summarizes funds, held purchase cost, and matched seven-day flip results below. Clicking **Review** opens a list without spending gold. Clicking **See why** explains an empty route.
- **Sidebar** — Green shows a projected queue gain. Finance shows the seven-day net in gold for zero or a gain and coral for a loss. An inactive period shows **No activity**.

Select an item to browse it with Up, Down, Page Up, Page Down, Home and End. Enter or Space stages the selected action. You still confirm trades in game. Escape leaves keyboard navigation. Typing in a search field or chat returns keys to text entry.

### 1. Sell (Your Bags)

- Evaluates every sellable bag stack against daily price trends (median plus MAD outlier filtering) after auction house cuts, expected deposit burn, and cost basis (purchase price or vendor sell price). Purchased lots are also compared against vendoring today so you do not list below merchant net value.
- Groups items into **Meets your profit goals**, **Hold — Wait for Rebound** (below 85% of trend), **Sell to vendor instead**, **Below your profit goal**, **Below your return goal**, **Kept or unavailable to sell**, and **Needs a price or cost**.
- **Bait and reset awareness** — When a loaded price file has order-book data (only files from older Companion versions do), Sell avoids undercutting 1 to 2 unit bait listings and lets posting hints follow confirmed resets above an old trend while keeping projected profit capped.
- Select any row to inspect its reason, unit prices, **Pin**, **Ignore**, profit breakdown, and **7d**, **14d**, **30d**, or **90d** price chart.
- At the Auction House, click **Sell** (or **Sell next** on the compact sell bar) to place the stack in the auction sell slot. SellThat fills the suggested price when available. If automatic placement fails, open Selling and select the stack yourself. Review the price and quantity and confirm the post yourself. When you confirm the staged post within 30 seconds, SellThat waits for bag confirmation before advancing to the next eligible stack.

### 2. Buy to Resell (Market Flips)

- Applies conservative buy checks — fresh today price (`age 0`), calm spread (35% or less, or up to 50% for 5+ per day liquid items at their 25th percentile), plus falling-market, 7-day floor, supply-wall, order-book wall, and deposit-burn checks.
- **Position sizing** — Caps each item at 20% of your scan budget and 2 days of estimated personal sales (your own rate when known, otherwise 25% of market volume), subtracting lots you already hold or have listed.
- **Auto-ignore and unverified demand** — Items that lost gold across 3 or more closed postings are filtered out automatically (toggle with `/st set autoignorelosers off`). Items with price history but no personal sales or Companion velocity display **`UNVERIFIED DEMAND (MAX 1)`** and cap buys to 1 unit.
- **Picks, Speculative, and Watchlist** — **Picks** requires sales evidence and a direct price check less than two minutes old where your budget and quantity clear the lowest price tier and resale is capped at the next listing. **Speculative** holds price-only deals and opt-in rising-trend items (`/st set allowrising on`), capped at 10% of remaining scan budget and exported separately to `SellThat: Speculative`. **Watchlist** exports all pinned items (`/st watch`) to `SellThat: Watchlist`.
- **Quick Scan and Live Changes** — Click **Quick Scan** (or type `/st qs`, or `/st qs 4306` for one item) at the Auction House to refresh the purchases on the open Buy page first, then each distinct unbound bag item, then up to 30 priority items (pins, due checks, held purchases, active auctions, and ranked deals). Stop anytime with **Stop** or `/st qs stop`. Use **Start monitoring** in **Live Changes** to rotate up to 12 throttled checks every 15 seconds while SellThat is visible.
- **Bait listings** — Sometimes one seller lists 1 or 2 items far below all others. When the next price is at least 25% higher, SellThat compares with that next price and shows both prices. This needs a complete **Quick Scan** result of that item from today. Three or more items at the low price count as real supply.
- **Scan progress** — The bar shows how much of a known total is complete. When the total is unknown or the background is transparent, read the status text. Stop clears Quick Scan progress.
- **Find and Gone** — Clicking **Find** searches Auctionator (or creates `SellThat: Pick`) and checks the first matching reply for up to two minutes. On WoW Forever, SellThat verifies live availability and hides sold-out items for the day. Click **Gone** in the inspector to hide a sniped deal right away.

### 3. Buy to Vendor

- **AH to Vendor** — Lists items priced below verified NPC vendor sell price from 1c profit upward using carried gold. **Each / stack** shows profit per item and for one purchase of up to 20 units. At 1s profit per item, one stack of 20 shows **1s / 20s**. Twenty separate singles show **1s**. SellThat picks the largest affordable whole auction at the lowest price, or up to 20 commodity units at that price. Today, Find and the vendor shopping list use the same recommendation. A scan without a current stack breakdown estimates one item. Run Quick Scan to check the available lots. Live client `GetItemInfo` vendor values override static data.
- **Learn vendor prices** — Runs automatically at the Auction House or on demand via **Learn vendor prices** (`/st learnvendor`) to cache live vendor sell prices cheapest first.
- **NPC to AH** — Lists zone-grouped limited-stock NPC recipes (`/st npc` or `/st npc all`) that resell on the Auction House for a net profit after fees and deposit burn, skipping recipes you already hold.

### 4. Finance and Portfolio

Open **Finance** in `/st` to compare **Both** sources. Open it in the SellThat auction tab to start with **Auction House**. Pick **Vendors**, **Auction House** or **Both** at any time. Your choice stays in place when you resize the report or change pages. Reopening the report restores the default for that window.

- **Net gold** — Received minus paid during the selected period. Vendors includes purchases and repairs. Auction House includes purchases, fees, deposits and refunds. Buying an item for 8g at auction and selling it to a vendor for 10g shows −8g under Auction House, +10g under Vendors and +2g under Both.
- **Daily comparison** — Select **Vendors** or **Auction House** to isolate a source. Select **Both** to compare them. Hover over a bar for exact amounts. Open **Daily values** and choose a date for its breakdown. Select **Back** to return to the overview with the same filters.
- **No activity** — No money moved for that source. A net of zero means receipts and payments balanced. Profit on matched flips is separate from these cash movements.
- **All gold sources** — Choose **Both**, open **On hand**, then select **All gold sources** for the full history. Open **Cash flow** for income and expenses or **Flip results** to compare projections with completed sales.

- **Review a pick (`/st history`)** — Shows the five most recent picks on your character (or focus one item with `/st history 7082`), including cost basis, quantity, resale target, cut, expected lost deposits, projected profit, reposts, and follow-up price checks.
- **Scorecard metrics** — Tracks **Gold/hour** from matched finished postings over estimated active trading time, **Purchase sources**, **Missing stock**, **Small sample** warnings (below 3 finished postings or 15 active minutes), **Strategies** win rate and holding time, **Plan vs. actual**, **Target reached**, and **Held today**.
- **Follow-up checks** — Quick Scan and Live Changes prioritize checks due at 1, 6, 24, and 48 hours (closing at 72 hours), excluding incomplete pages and your own listings.
- **Money by source** — Tracks **Received**, **Paid**, and **Net** from real `GetMoney` changes (such as Quest rewards, Loot, Repairs, and AH invoices counted once). Delayed loot payments move from **Other (unknown)** to **Loot** once confirmed. Gaps from playing on another computer appear under **Unrecorded change** without inflating income.
- **Performance Leaderboard and Realm Net Worth** — Ranks top 10 daily-return winners and capital traps (with one-click **Ignore**), and summarizes liquid gold, active auctions, and alt inventory across your realm (`/st portfolio`).

### One-Button Daily Routine and Live Sniper

- **Action Queue (`SellThatActionBtn`)** — Run `/st macro` to create a `/click SellThatActionBtn` macro and bind it to a key or manual scroll wheel. Each physical input runs one queued action — collecting auction mail (when Auction House is on), selling tagged AH-to-vendor flips that pass **Profitable** checks at a merchant (when Vendors and Profitable are on), canceling meaningfully undercut auctions (capped per day, ignoring tiny or 1-unit undercuts, disable with `/st set skipcancels on`), staging qualifying bag stacks in Auctionator Selling, or opening your next `SellThat: Flips` search.
- **Live Sniper (`/st snipe`)** — Evaluates the currently loaded Auction House page for buyout deals and (on Classic Era item views) ending-soon `SHORT` bid snipes using the same demand, position-cap, supply-wall, and deposit-burn rules. Always confirm stack size and total before buying.

## 4. Presets, Profiles, Appearance, and Companion Setup

- **Presets and Profiles (`/st settings`)** — Under **Home** (when Auction House is on), pick **Starter** (3 days, 10s profit, 10s per 1g, 5% budget), **Balanced** (5 days, 50s profit, 20s per 1g, 10% budget), or **Strict** (7 days, 1g profit, 30s per 1g, 5% budget), or customize values under **Advanced**. Changes save immediately with one-click **Undo** in the title bar. Under **Profiles**, share one profile across your account or keep separate profiles per character.
- **Profiles** — The line below **SellThat** shows the active profile, such as **Profile: Default**. **Switch profile** changes between your personal settings and shared Default. **Existing Profiles** selects a saved name. Changes affect everyone using that profile. Price history and ledgers stay with the account.
- **New** starts with Starter settings. To keep your current settings under a new name, open **Advanced → Buying rules**, enter a unique name in **Save current as profile** and press Enter.
- **Copy From** replaces your active settings. **Reset Profile** restores Starter settings. **Delete a Profile** lists only unused named profiles. Check the names before you confirm. Changing the active settings clears Undo.
- **Useful `/st set` examples** —
  - `/st set budget 50g` (fixed cap) or `/st set budgetcopper off` (return to percentage of carried gold).
  - `/st set allowrising on` (opt in to speculative rising-trend momentum flips).
  - `/st set skipcancels on` (skip auction cancels in the one-button queue).
  - `/st set maxcancelsperday 2`, `/st set minundercutbp 100`, `/st set mincanceldepth 2` (tune anti-churn cancel guards).
  - `/st set requiresupply off` (show Buy items with an unknown listed count while Companion data is current).
- **Advanced** — Use **Scan options** for price history, scan size and auction fees. Under **Buying rules**, edit gold, silver and copper together. Press Enter to save the whole amount or Escape to discard your edit. Use **Undo** to reverse a change before closing Settings. The price reference changes the comparison in item details. It leaves buying rules and vendor protections unchanged.
- **Appearance and Report position** — Settings → Appearance → **Theme** has the theme, size, window color and opacity. Size goes from 25% to 250%. It changes the report, Settings, the log and questions. The vendor window and the sell bar keep their size. You can share one theme with all compatible addons. With the standard look, SellThat follows a shared theme that you set in any of them. Your own theme or look stays until you choose **All compatible addons** and change something there. On the **Notices** tab, choose the place and look of the two SellThat notices: a bought item that arrived to resell, and listings that changed. All other messages stay in chat. On the **Report window** tab, select **Move**, drag the sample and select **Done** to save its position. Use **Reset position** to center the report for the active profile. Choose a **Theme** to change the colors of all SellThat windows at once. Your own surface color wins over the theme. Select **Use theme color** to go back. New profiles start with the Classic theme at 100% background opacity. Profiles from before 1.1.0 keep their look, and background, text, and icon or chart opacity adjust independently.
- **SellThat Companion** — Launch **SellThat Companion**, pick your `Interface/AddOns` folder, choose your market, choose a data source plugin under **Data Source**, and click **Sync Now**. The Companion has no data source of its own. Without a plugin, prices already in the game stay. The plugin sets the shortest time between syncs, and the wait grows after failed syncs. Companion atomically writes the sibling `SellThat_Data` addon so SellThat updates never erase your history. Type `/reload` in game to load updated prices. See [companion/README.md](../companion/README.md) for `watch`, `export`, and offline analytics CLI commands.
- **Background refresh** — In the Companion, turn on **Refresh prices in the background** and choose how often. It works with the window closed and after a restart. Type `/reload` or log in to load the new prices. Turn it off before you delete the Companion. See the [Companion README](../companion/README.md#background-refresh).

## 5. Troubleshooting

If a settings page fails, select **Retry** to load it again. Your saved settings stay unchanged.

### Vendors Mode Troubleshooting

If a sale confirmation cannot open, the batch is cancelled. Reopen the merchant and review a new selection before approving it.

- **Held by another addon** — Another addon asked SellThat to keep the item, or it could not check the item. Select the row to read the reason. Change it in that addon.
- **Junk items are going to Held** — Read the reason in the row: gear option, appearance, tool, ammo or crafting item, equipment set, verified demand, sustained value, a check that is not ready or a KeepThat lock. You can sell unlocked items one by one from Held. The support summary counts the reasons of your last visit.
- **Non-Junk stacks stay in Held even after syncing Companion** — Non-Junk items need a quote from today (`age 0`) plus at least 3 price days (or your strategy's `Price days needed`), vendor payout above both today's auction net and the 14-day high, and positive profit above recorded purchase cost. Run an Auctionator Full Scan or sync **SellThat Companion** today and `/reload`, and verify that your purchase cost was recorded for all units in your bags.
- **Auto-sell Junk did not run** — Verify both **Vendors** and **Auto-sell Junk on open** are enabled in `/st settings`, you are out of combat, and **KeepThat** (if installed) is up to date and active.
- **A direct bag sale is missing from Sold** — Enable the merchant window and Sold ledger before selling. SellThat checks bag changes, buyback entries and gold. Unrelated transactions during a sale can prevent confirmation.
- **Merchant batch stopped early** — SellThat stops if a stack moves, a price changes, combat starts or the server takes too long to confirm a sale. Check your bags and the updated list before you sell again.

### Auction House Mode Troubleshooting

- **`/st` opens Settings instead of the report window** — **Auction House** is turned off. Open **Home -> Features** in `/st settings` and enable **Auction House** (or run `/st set auctionsenabled on`).
- **Trading commands say Auction House is off** — Re-enable **Auction House** in `/st settings` or with `/st set auctionsenabled on`.
- **Rows show `UNVERIFIED DEMAND (MAX 1)`** — SellThat has price history for the item but no personal sales or Companion velocity yet, so it caps buys at 1 unit. Sync with **SellThat Companion** or build 3 or more completed sales of your own.
- **Buy to Resell is empty** — Check your **Buying limit** on Home (remember each item is capped at 20% of scan budget), check the *Other scan results* disclosure, or run an Auctionator Full Scan or Companion sync. While Companion data is current, **Require market supply count** hides items whose listed count is unknown. Data is current when its export day is no older than **Maximum price age in days**. An item with an older price day has no count. Older data hides nothing.
- **Held says "Price days: 1 of 3"** — SellThat saw a price on 1 day and needs 3. Scan on more days, switch to **Starter** (3 days), or sync up to 90 days of history with **SellThat Companion**. The price days needed cannot exceed **Vendor history (days)**.
- **SellThat cannot find Auctionator** — Enable Auctionator. No price source is active without it, unless SellThat Companion data is loaded.
- **Minimap button is missing** — Run `/st set minimap on` or enable **Show the minimap button** under **Settings → Home**.

### Diagnostics, Library Versions, and Log Copies

- **About → Libraries** — Compare the packaged LibThatThat version with the active version. Another addon may supply a newer version. Open **CLI** for commands and help.
- **Diagnostic log (`/st log`)** — Type `/st log`. SellThat keeps the latest 200 events in account history. Search to filter the list. **Support summary** opens the debug report with versions, feature status and diagnostic counts. **Show debug report** under **Advanced → Debug** opens the same report. **Visible events** opens a preview of recognized login, sweep and audit events in the current results. It omits other events and private details. Review the preview, press Ctrl+A to select everything, then Ctrl+C to copy. No command sends this text to another player.
- **Log privacy** — SellThat hides private or unrecognized details before you search or select text. The saved history stays intact. Refresh keeps your selection if the text stays the same. New events do not change an open copy preview.
- **Log keyboard controls** — Press Tab in Search or the event list to focus the first available action. Shift+Tab starts at the last one. Arrow keys skip unavailable actions. Enter or Space runs the selected action once. Escape closes a preview or clears action focus. Clear always asks for confirmation.
- **Recording (`/st debug`)** — Recording is on by default. `/st debug off` stops it and `/st debug on` starts it again.
- **Clear (`/st log clear`)** — Select **Clear recording** in the question to remove all recorded events, including those hidden by the filter. **Cancel** keeps everything. The question also shows when the log is empty. This keeps sale records, profiles, ledger entries and CheckThat runs. Closing the log or changing profiles cancels a pending clear.

# merchant-window Specification

## Purpose

Help players sell appropriate bag stacks at the merchant while protecting items they still need.

## Requirements

### Requirement: Merchant review
The optional SellThat window SHALL show enabled Junk, Profitable, Held and Sold tabs in order. Non-Junk reviews SHALL show payout, known profit, quote age, current auction net and highest net over 3–30 days, initially 14 days.

#### Scenario: Price warning
- **WHEN** non-Junk data is stale, missing, too sparse or any observed net beats the vendor
- **THEN** the stack goes to Held and cannot sell automatically

#### Scenario: Purchase cost
- **WHEN** an unprotected non-Junk stack has adequate current evidence, positive recorded profit and no better observed auction net
- **THEN** offer it in Profitable, otherwise route price warnings to Held

#### Scenario: Verified gray demand
- **WHEN** an item has verified demand or sustained auction activity
- **THEN** hold it for manual review. Default demand requires three distinct matched auction receipts across two UTC receipt days in the last 14 days including today. Each receipt must beat vendor value by at least 5 silver per unit after actual consignment. All four limits are profile settings available with the window off.
- **AND** count only this market, using same-character receipts for legacy postings without market keys. Isolated prices, spikes and estimated velocity alone SHALL NOT block a sale.

#### Scenario: Incomplete checks
- **WHEN** a source fails or a required protection check cannot complete
- **THEN** block the sale even if there is no verified demand

#### Scenario: Bag sales
- **WHEN** the player views Held
- **THEN** keep a note outside the scrolling rows that SellThat locks do not prevent direct sales from bags

#### Scenario: No auction data
- **WHEN** a vendorable gray passes protection checks and has no auction data
- **THEN** allow it without requiring scans, optional price providers or minimum history

#### Scenario: Optional Junk categories
- **WHEN** the player changes the gray gear, white item or white gear options
- **THEN** use the same Junk queue, including with the window off. Weapons, armor and clothing cannot enter via ordinary whites.

#### Scenario: Quest lock
- **WHEN** an item starts a quest, belongs to a quest or cannot complete its quest check
- **THEN** block automatic, manual, shortcut and batch sales even for inactive quests.

### Requirement: Items held by other addons
SellThat SHALL ask all other addons through LibThatThat before every merchant sale and before it stages an auction stack. A keep answer, a failed answer and a question that cannot be asked SHALL block the sale. No answer SHALL NOT block it. KeepThat SHALL be left out, because its own check decides. The player SHALL see the title of the addon and its reason as plain text.

#### Scenario: Answer changes after the list
- **WHEN** an addon starts to hold an item after SellThat listed it for sale
- **THEN** the sale or the staging stops and the item shows as held

#### Scenario: Older library
- **WHEN** the active LibThatThat has no messages between addons
- **THEN** sales work as before

### Requirement: Safe merchant sales
SellThat SHALL recheck the open merchant, stack identity, count, value and protections before every sale. Explicit keeps, ignored and protected items and an unresponsive loaded KeepThat SHALL block all sales. The window SHALL offer no sale during checks.

#### Scenario: Automatic gray sales
- **WHEN** the merchant opens with auto-sell enabled (default off)
- **THEN** hide Junk, show progress during checks and sell only cleared Junk stacks once on that opening. Judged stacks that were not sold keep the Junk tab

#### Scenario: Manual sale
- **WHEN** a player clicks Sell on an unlocked stack, including a price warning in Held
- **THEN** sell that stack without confirmation

#### Scenario: Bulk selection
- **WHEN** a player clicks Sell All
- **THEN** include only unlocked stacks from that tab and confirm count and payout unless confirmation was disabled. Leave out uncollected or unconfirmed appearances, tools, supplies and equipment set items: each needs its own Sell click

#### Scenario: Scrolling selection
- **WHEN** a tab contains multiple stacks of one item or locked rows
- **THEN** scroll the list after five rows and keep the full tab’s sellable stack and distinct item counts visible

#### Scenario: Closure
- **WHEN** the merchant closes during processing
- **THEN** cancel pending work and hide the window

### Requirement: Shared merchant docking
SellThat SHALL use the pinned LibThatThat scrolling companion for the merchant when supported. Earlier active libraries SHALL keep their existing helpers and a native merchant fallback.

#### Scenario: Limited space
- **WHEN** the merchant moves, resizes or shares space with another companion
- **THEN** dock or cycle through available windows, cap height at the merchant, and preserve the selection without a sale

#### Scenario: Scroll range
- **WHEN** stacks or available height change
- **THEN** preserve the scroll offset within range, reset on tab change, and keep controls outside the list

### Requirement: Independent vendor controls
Automatic sales of Junk SHALL default off and run once on opening an actual merchant even with the SellThat window disabled. The window, Profitable, Held, Sold and sale chat SHALL each default on.

#### Scenario: Background sales
- **WHEN** the window is disabled
- **THEN** suppress its features and ledger without changing saved preferences or disabling Junk protections, automatic Junk sales or chat

#### Scenario: Individual controls
- **WHEN** a feature is disabled
- **THEN** omit its actions and tab without weakening protections or enabling a different sale path

### Requirement: Verified vendor receipts
Every SellThat vendor action SHALL report each confirmed stack once with its item, quantity and actual proceeds. Junk batches SHALL end with their confirmed totals.

#### Scenario: Reporting
- **WHEN** a sale is verified
- **THEN** use enabled chat for a tagged item and coin receipt and enabled Sold for a newest-first row and fixed visit total

#### Scenario: Interruption
- **WHEN** a batch stops
- **THEN** include only confirmed stacks and clear visit history when the merchant closes

#### Scenario: Direct player sales
- **WHEN** the player sells from bags during a visit with Sold enabled
- **THEN** count the confirmed proceeds once, label the source Player, label addon sales SellThat and keep the method available on hover

### Requirement: Junk eligibility
Gray (quality 0) items SHALL be Junk. Gray weapons, armor and wearables SHALL follow `junkGreyGear` (default on, also for existing profiles): when off they are held with a warning. White weapons and armor SHALL need `junkGear` (default off) and an appearance that is collected or does not exist. `junkWhites` (default on for new profiles; an existing profile keeps its value, or off when it stored none) SHALL admit only white Miscellaneous Junk without an equip slot, and nothing else white. A quality 1 Junk item with a clear auction value SHALL be held with a warning; a failed price source holds it.

#### Scenario: Gray gear appearance
- **WHEN** the appearance is collected, or there is none to collect
- **THEN** the gray stack is Junk
- **WHEN** the appearance is confirmed not collected
- **THEN** hold it with a warning; manual Sell works and it never sells automatically
- **WHEN** the lookup fails
- **THEN** it is Junk and judged

#### Scenario: Valuable white item
- **WHEN** `Rules.ClearAuctionValue` is true for a white Junk item or opted-in white gear
- **THEN** hold it with the sustained market warning; manual Sell works and it never sells automatically
- **AND** gray items are not tested this way, and a Companion bucket chosen by faction fallback gives no quote

### Requirement: Supplies are kept
Ammo of any quality, and thrown weapons, reagents, trade goods, recipes and profession equipment above gray quality, SHALL never be Junk, whatever the Junk options and auction prices say. This check SHALL come before the gear rules, because ammo has an equip slot. SellThat SHALL hold these stacks with a warning and leave them out of automatic sales, Profitable, the vendor shortcut and every Sell All. A manual Sell on the row SHALL work. Only a stack whose units are all covered by lots bought to sell to a vendor SHALL follow the normal price checks instead.

#### Scenario: Ammo with white gear on
- **WHEN** white arrows have no appearance to collect and `junkGear` and auto-sell are on
- **THEN** hold them; they do not sell automatically

#### Scenario: Worthless material
- **WHEN** auctions pay less than the merchant for a white trade good
- **THEN** hold it

#### Scenario: Material bought for a profession
- **WHEN** a trade good was bought under the vendor price without the vendor route
- **THEN** hold it and do not offer it in Profitable

#### Scenario: Material bought to sell to a vendor
- **WHEN** vendor-route lots cover all units in the bags
- **THEN** apply the normal price checks, so it can enter Profitable

### Requirement: Tools and equipment sets
A white tool SHALL never be Junk: weapons of subclass 14 or 20, items with an on-use spell, and the listed tool item IDs. An unknown answer SHALL hold the item. A gray or white item in an equipment set SHALL be held with a warning. A set lookup that fails SHALL hold the item.

#### Scenario: Collected tool with white gear on
- **WHEN** a white Mining Pick has a collected appearance and `junkGear` is on
- **THEN** it does not sell automatically

### Requirement: Warnings instead of stale locks
A rebound hint SHALL NOT affect a Junk item. For other items it SHALL be a warning that allows manual Sell from Held.

#### Scenario: Rebound
- **WHEN** a gray stack has a price below 85% of trend
- **THEN** it stays Junk

#### Scenario: Bulk sale from Held
- **WHEN** a player clicks Sell All on Held
- **THEN** leave out uncollected or unconfirmed appearances, tools, supplies and equipment set items: each needs its own Sell click

### Requirement: Judged sales
A sale that rests on a judgment (an unconfirmed appearance) SHALL be judged. Judged stacks SHALL sort last in every batch. At most 12 SHALL sell automatically per visit, and none when both merchant chat and the Sold tab are off; the rest stay on the Junk tab. The Junk tab and the Sell All confirmation SHALL mark them before the sale. The Sold tab SHALL show an amber name and the word Check as the source, the reason in the tooltip and an amber summary that names Buyback. After an automatic batch with judged sales the window SHALL open on Sold when enabled. Chat SHALL print the reason after each judged receipt and one summary after the batch.

#### Scenario: Buyback limit
- **WHEN** fourteen judged stacks are eligible on opening
- **THEN** twelve sell after all other Junk and two stay on the Junk tab

#### Scenario: No channel
- **WHEN** merchant chat and the Sold tab are both off
- **THEN** judged stacks do not sell automatically

### Requirement: Late data
When a Junk candidate is held only because data was not ready or its bag slot was busy, or a gray gear stack is judged because its appearance lookup returned nothing, SellThat SHALL recheck those stacks once about one second after the first pass on opening, before the single automatic batch.

#### Scenario: Data arrives
- **WHEN** item data arrives within that second
- **THEN** the stack sells in the same batch

#### Scenario: Appearance arrives
- **WHEN** the appearance of gray gear answers within that second
- **THEN** the stack follows the answer
- **WHEN** the lookup still returns nothing
- **THEN** it sells as a judged stack

### Requirement: Held reasons
Held SHALL name the cause when known: quest check, appearance, market data, item data or bag slot. SellThat SHALL log one line per merchant visit with counts per held reason, judged stacks and gear appearance results, without item or character names, and include it in the support summary.

#### Scenario: Visit log
- **WHEN** a merchant visit finishes its first check
- **THEN** one line records the counts

### Requirement: Possible price history
The price days needed, at least 3, SHALL fit in Vendor history. Typed edits and `/st set` SHALL reject either direction and name both numbers. A saved, copied or switched profile SHALL raise Vendor history and SHALL NOT lower the price days. A strategy that needs a longer history SHALL extend it only after confirmation. Undo and reset SHALL NOT restore an impossible pair.

#### Scenario: Short history
- **WHEN** Vendor history is 5 days and the player sets 6 price days
- **THEN** reject the edit and show 6 and 5

#### Scenario: Too few days
- **WHEN** a stack has fewer price days than required
- **THEN** show the days seen and the days required

### Requirement: Held next step
An expanded Held row SHALL show one next step on the status line, for locks and for warnings. A step SHALL NOT offer a sale for a locked stack. "No recorded cost" for all units and "No gain on cost" SHALL be separate reasons. Held SHALL say that quest items are not listed and never sell.

#### Scenario: Looted stack
- **WHEN** no recorded cost covers all units
- **THEN** say to click Sell if the item was looted

#### Scenario: Empty Profitable
- **WHEN** Profitable is empty and the enabled Held tab is not
- **THEN** point to Held

### Requirement: Earlier high price
A stack held for an earlier higher auction price SHALL show that net high for the stack and its age in the row. Days that tie SHALL report the newest.

#### Scenario: Tie
- **WHEN** the same high was seen 5 and 3 days ago
- **THEN** show 3 days

### Requirement: Missing price source
When no price source is active, the merchant window and the auction house opening message SHALL say that Auctionator is missing, and SHALL NOT ask for a full scan. A mode that is off SHALL NOT prompt.

#### Scenario: Vendors only
- **WHEN** Auction House is off and no source is active
- **THEN** only the merchant window says Auctionator is missing

### Requirement: Merchant for Self-Found characters
For a Self-Found character, auction prices, demand and market activity SHALL NOT hold or release a stack. Every other hold and protection SHALL stay. A stack that is not Junk SHALL stay in Held with the reason Not junk.

#### Scenario: Junk with an auction value
- **WHEN** a gray stack has a sustained auction value and the character is Self-Found
- **THEN** it is Junk and can sell

#### Scenario: Protected stack
- **WHEN** KeepThat protects a gray stack of a Self-Found character
- **THEN** the stack stays in Held

### Requirement: Bait at the merchant
The merchant review and the sold comparison SHALL use the next price when today's search shows a bait listing (profit-rules, Bait listing).

#### Scenario: Auction pays more than the bait
- **WHEN** one unit is listed under the vendor price and the next price pays more than the vendor after fees
- **THEN** the stack stays in Held

### Requirement: The game's own Sell All Junk
While the game asks to confirm its own Sell All Junk, SellThat SHALL warn with the number of gray stacks with a vendor price that it holds. It SHALL count bound stacks and stacks whose data has not loaded, and SHALL leave out bags that the player excluded from that button. The warning SHALL show in the merchant window, or in chat when that window is not open. It SHALL end with that question. SellThat SHALL NOT press the button, answer the question or hide it.

#### Scenario: Held gray stack
- **WHEN** KeepThat protects one gray stack and the game asks to sell all junk
- **THEN** SellThat says that the game will sell 1 held stack and that Cancel keeps it

#### Scenario: Nothing held
- **WHEN** SellThat holds no gray stack
- **THEN** there is no warning

#### Scenario: Question closed
- **WHEN** the question closes or another question takes its place
- **THEN** the warning ends

# Addon design integration guide

Use this guide to adapt the [SellThat trading design](mockups/trading-room.html) from old issue 66. The reusable part is how a player finds an action, checks its reason and sees the result. Each addon owns the underlying decision.

For host-specific behavior and focused tests, see [SellThat UX checks](../AGENTS.md#ux).

## Reference implementation

| Player decision | SellThat behavior | Transfer to another addon |
| --- | --- | --- |
| Where am I? | Settings-style sidebar, gold leading edge and compact selector | Keep labels and selection stable as the available width changes. |
| What needs attention? | Today lists bag sales, vendor deals and resale picks with reasons. | Put the most useful task first and give each task a verb. |
| How do I compare? | One fixed-height list and a separate scrolling inspector | Select by object identity. Keep the list still while evidence changes. |
| Where do I act? | Auction tab and optional compact bar with Review and Sell next | Keep shortcuts near the host. Leave the host in charge of confirmation. |
| What opens first? | `/st` opens Today. Per-page selection and scroll survive a return. | Make the main command predictable and preserve detailed work. |
| What should I read first? | Reason, item, evidence, then deeper history | Lead with the blocker or evidence for action. Say what is unknown. |
| What happens after confirmation? | A matched SellThat post and refreshed bag count lead to another review. | Advance only on the owning system’s success event. Leave unrelated work alone. |

Use [Settings.lua](../SellThat/UI/Settings.lua) for the reference hierarchy, [Layout.lua](../SellThat/Model/Layout.lua) for measurements, [Report.lua](../SellThat/UI/Report.lua) for binding and [View.lua](../SellThat/UI/View.lua) for host transitions. See [layout measurements](ux-layout.md) for the 600-unit navigation and 624-unit content thresholds. The two widths use different parents. Measure each addon’s labels, controls and host reservations before choosing its thresholds.

## Carry a pattern into another addon

1. Name the player's question and the next safe action. Put the answer and action together. Move detailed evidence into a disclosure or an inspector.
2. Choose a public LTT surface for the task. Use one shared settings window, one report with a standalone and an auction host, and one merchant companion. Keep native tab and minimap integration in the host.
3. Assign each fact a role. Use a normal heading for the task, a readable body font for the answer and secondary text for source or age. Reserve gold for selection and headings in SellThat. Add words to every warning and outcome. Supply a text fallback when an icon or font is missing.
4. Group related settings under established landmarks such as Home, Appearance, Advanced and About. Keep feature labels specific. Show the active scope and the effect of changes. Keep disabled values. Preserve existing profiles, defaults, command aliases and storage boundaries.
5. Measure the translated labels at the available width. Collapse navigation before shortening the answer. Keep the selected object, focus and scroll position when changing layout. If the object disappears, clear its action and explain why.
6. Start persistent surfaces on the LTT default colors, with a theme picker and a player color. At zero background opacity hide the fill and border. Verify independent text and icon opacity, readable focus and selection and matching previews.
7. Keep the original route when a capability is missing. Show one recovery step. Never convert missing data to zero. Never let a preview send requests, change a ledger or commit a gameplay action.

## Adoption map

These paths are relative to each sibling checkout. The current implementations provide starting points for a DESIGN.md refresh.

| Addon | Start here | First behavior to verify |
| --- | --- | --- |
| SellThat | SellThat/UI/Settings.lua, Report.lua, Widgets.lua, AHTab.lua, SellBar.lua | A player can move from strategy to qualifying stacks, inspect one and return from Selling without losing context. |
| KeepThat | KeepThat/Options/Options.lua and KeepThat/UI/Toast.lua | Keep integration submenus. Verify stacked notifications keep the item and reason together during a move. |
| Closest Vendor | ClosestVendor/Presentation.lua, Move.lua and Tracker.lua | Keep navigation visible while the user previews a notification. Cancel restores the saved anchor. |
| Don’t Do That | DontDoThat/UI/Style.lua, Demo.lua and AlertBanner.lua | Preserve warning priority and the existing notification choice. A demo must leave live warning state intact. |
| CheckThat | CheckThat/UI/Card.lua, Tracker.lua and Options/Options.lua | A category retains its status in words and count. Opening its items must not run a test step. |

## Proposed DESIGN.md updates

These additions fit the section headings in KeepThat’s shared presentation contract v1. They are proposals for the sibling repositories.

| Existing section | Proposed text |
| --- | --- |
| 2 · Visual vocabulary | Use the normal body font for the current answer. Use smaller text for its source. Pair color with a label. Use one leading edge for the active destination. |
| 3 · Settings window and control sizing | Use LTT’s settings hierarchy, native page descriptors and sizing. Route every entry point to the same window. |
| 4 · Page context | Open on Today. Each task names its reason and next action. Keep one selection inspector beside a wide list or over a compact list. Back restores the list. |
| 6 · Opacity, scale and migration | Preserve explicit values on upgrade, including false and zero. Apply new defaults only where a value is absent. |
| 8 · Preview and demo fidelity | Use production controls with fixture data. Review, stage and confirm are distinct actions. Simulated outcomes never update a real record. |
| 11 · Reuse boundaries and validation | Record the event that confirms success and the data refresh required for the next selection. Verify cancellation, duplicate events and changes in either order. |

For Closest Vendor, keep travel guidance on screen during inspection. For Don’t Do That, let critical warnings interrupt routine notices. KeepThat can show a protection reason before item metadata. CheckThat should retain its test order and the difference between a claimed pass and verified evidence. Small notifications need no sidebar.

## CheckThat plan compatibility

Both in-game plans compare `entry.version` with a minimum using `op: ge`. The foundation offline step uses `versionAtLeast` in [sellthat.hooks.lua](../plans/sellthat.hooks.lua) because a literal return value would require equality. Keep the minimums aligned. The startup test independently checks the reported build. Replaying a plan checks the order of the cards. It cannot verify a live auction, rendered text or gold receipt.

## Optional browser checks

Use the CheckThat 1.6.0 source checkout. SellThat and its standard gates have no browser dependency. See the [rendered plan](plan-verification.md#browser-review) for the required Settings and Log checks. To capture the timelines from the SellThat root, run the command below. Add `VISUAL_ARGS="--art $ART"` for extracted game media.

```sh
make visual CT=../wow-checkthat/tools/ct
```

Open `build/visual-auction/index.html` locally. Choose Era or Forever. For Settings and Log, check both copy previews over the filtered list. Compare `support-over-log`, `events-over-log` and `back-to-log` at both scales.

For **Merchant companion browser journey**, check that status and column labels clear the tabs. Only the selected tab has a gold underline. Check the spacing between Junk, Profitable, Held and Sold. Sold ends the row. Compare `merchant-open` with `merchant-last`. The 17th stack must appear while the payout stays fixed. The fixture sets the scroll offset because the simulator does not enable the stock template's wheel handler. It counts every sale request and requires zero.

To exercise one browser action, use the following command. Repeat for Forever and choose a fresh output directory each time.

```sh
../wow-checkthat/tools/ct test SellThat --tests tests/visual --client era \
  --name 'Merchant companion browser journey' --art "$ART" \
  --live --pause-at merchant-last --render build/merchant-era-last
```

At `merchant-last`, click **Item 60017 x1**. At `merchant-detail`, click **Sell All**. At `merchant-confirm`, click **Cancel**. Use a separate run for each pause. Click **Resume test** after each action. Only use these instructions in the local CheckThat viewer with synthetic inventory.

For the auction house, compare `auction-house-open`, `sellthat-open`, `resale-list`, `resale-scrolled`, `item-selected` and `item-loaded`. The selected item changes from **Item 20007** to **Silk Market Sample** in the row and detail pane. The Lua checks require one redraw without a market refresh. The scan contains 8,000 synthetic prices. The host tabs use fixture widths and client-specific Blizzard anchors.

Choose **Log previews over Settings and Log** for the overlap check. Compare `support-over-log`, `events-over-log` and `back-to-log`. The pointer stays on the Log close button. Each preview editor must receive input there until Escape. Inspect the paint order separately. Reject a baseline with a background close icon, text or scrollbar above the preview. See [LTT #71](https://github.com/NullStatBonus/wow-libthatthat/issues/71) and [CheckThat #1033](https://github.com/NullStatBonus/wow-checkthat/issues/1033).

To drive the auction test, start one client with the command below. Repeat with `--client forever` for the second client.

```sh
../wow-checkthat/tools/ct test SellThat --tests tests/visual \
  --name "Auction house browser journey" --client era \
  --live --pause-at auction-house-open --render build/visual-live-era
```

Open the private local URL. Click **SellThat**, then **Buy to Resell**. Scroll down five wheel steps over the list and click **Item 20007**. Check the details, then click **Resume test**. To automate those actions with Node, Playwright and Chromium, run `node tests/visual/auction.cjs "$URL"` in another terminal with the printed URL stored in `URL`. Check the final Lua result in the first terminal. Keep URLs, renders and baselines private.

Supply a fresh private folder as the second argument to save the live Today, resale and selected-item screenshots. Resume writes the input recording to the render folder. Replay it with the same client, test and checkpoint.

```sh
node tests/visual/auction.cjs "$URL" build/browser-era
../wow-checkthat/tools/ct test SellThat --tests tests/visual --client era \
  --name "Auction house browser journey" --pause-at auction-house-open \
  --replay-input build/visual-live-era/input.json --render build/replay-era
```

For visual regression testing, inspect the static timeline first. Use `../wow-checkthat/tools/ct visual approve build/visual-auction` to save local references. Rerun `make visual CT=../wow-checkthat/tools/ct`, then run `../wow-checkthat/tools/ct visual test build/visual-auction`. A matching screenshot with unresolved assets still has incomplete fidelity.

### Replay installed Auctionator

Use trusted local addons, Node with Playwright and Chromium, and the CheckThat source checkout. Point `ADDONS` at the matching client's AddOns directory. Add `VISUAL_ARGS="--art $ART"` for local game media.

```sh
make visual-market CT=../wow-checkthat/tools/ct CLIENT=forever ADDONS="$HOME/mnt/wow/_forever_/Interface/AddOns"
make visual-market CT=../wow-checkthat/tools/ct CLIENT=era ADDONS="$HOME/mnt/wow/_classic_era_/Interface/AddOns"
```

Each run stages this checkout and the installed Auctionator in a new private `build/market-*` directory. Forever also copies the Companion TOC and `SellThat_Data/OutsidePrices.lua`. Keep the directory private. The replay starts with empty saved variables and leaves the game installation untouched.

Forever needs a single faction market with a current Silk Cloth quote, supply, speed and history. The test sets the simulated clock to export time. It uses one price tier per item with a fresh quote and listed quantity, up to SellThat's 8,000-item limit. Companion supplies aggregate quantities. Individual listings, sellers and second prices are unknown. Era uses two synthetic one-item Silk Cloth lots because the Forever data belongs to a different market.

The test feeds scan data into Auctionator and sends its update event. On CheckThat builds with the stock auction window, the test requires Blizzard categories, Auctionator tabs, an available scan control and zero SellThat tab conflicts. Chromium clicks **SellThat** and then **Quick Scan**. The browser saves `tabs.png` before entering the tab. Toolkits without an auction window report standalone coverage only.

CheckThat answers client queries from the simulated listings. Inspect `ready.png`, `scanning.png`, `result.png` and `render/input.json` in the run directory. After the browser resumes the test, an empty search must clear the live offer and preserve the stored price. The simulated balance must stay unchanged.

To replay a recording, set `RUN` to that run directory and `CLIENT` to its client. Use the same game media options as the original run.

```sh
../wow-checkthat/tools/ct test "$RUN/SellThat" --client "$CLIENT" --ui-source \
  --tests tests/market --name 'Installed Auctionator market replay' \
  --pause-at market-ready --replay-input "$RUN/render/input.json" --render "$RUN/replay"
```

## SellThat checks still required in game

Run on **Classic Era 11509** and **WoW Forever 16001**. Record client, scale, locale, addon versions and the result for each case. Use a character and trade the player intended to make.

1. Open `/st` with full and empty bags. Resize across both thresholds. Check the sidebar edge, compact selector, filters, task reasons, chart controls and long prices for overlap. Repeat at another UI scale and with a longer translation.
2. Select a row, scroll evidence, switch pages and return. Check arrow keys, Escape, search focus and combat lockdown. Verify no hidden controls intercept clicks. At zero background opacity check every accent, separator and chart background.
3. Open the auction house with Auctionator. Confirm the current host tab stays selected on entry. Inspect placement above and below the host, the no-room fallback and the saved bar toggle. Repeat with Auctionator disabled and with stale data.
4. Review, stage and cancel a stack. Confirm the list does not advance on cancellation. On a real post, verify the sell slot, price and quantity yourself. Check the return to Sell after confirmation and the bag update. Repeat for a split stack and the last eligible item. Check a manual post leaves the active page alone.
5. Review verified, speculative and recovery-only purchases. Check a changed price blocks the old recommendation. Verify Quick Scan, Live Changes, both vendor routes and exports. Compare a collected invoice with Finance. A posting alone must never appear as realized profit.
6. Verify the [minor 20 package](library-verification.md#libthatthat-20) and the two minors in About. At 100% and 75% scale leave `/st settings about` open. Open `/st log`, filter for `login`, scroll and drag Log left and down. Place its close icon under each centered copy preview. Check that the preview covers all underlying text, controls and scrollbars. Click, select and scroll over the overlap. Check that only the foreground window responds. Copy into a local editor. Press Escape and check the filter, scroll and close button. Reopen with a KeepThat export. Drag, refocus, close in each order and cancel Clear.
7. Resize Log to 340 × 270 and then widen it. Try black and charcoal at full and zero background opacity. Check shared buttons, Finance cards, progress and history with an opaque foreground over a transparent background. Compare hover, press, focus and selection in grayscale. Type a search with no matches. Check the reason, then Tab, Shift+Tab and arrow navigation. Enter and Space must act once. Enter combat or open another window and verify covered actions stay idle. Escape must dismiss only the front layer.
8. Open `/st profiles` at full and low scale. Check all six rows and the current name. Use a disposable profile. Cancel a switch with Escape. Create a new profile, then use **Save current as profile** on Advanced. Reload and check both profiles and the ledger. Confirm that Switch, Copy From, Reset and Delete each ask once. Verify that a second character's assigned profile is absent from Delete. Check for blocked actions and taint errors.

9. Select a few letters in Log, then refresh with no new events. Check that the selection stays in place. Attempt an edit, tab to the footer, open a preview and wait for a new event. Verify that the preview stays frozen. Clear only on a disposable account.
10. Start and stop Quick Scan. Check the active Auctionator scan row, an unknown count and the header at zero background opacity. Text stays visible. The history panel retains its own fill. Verify keyboard movement and chat entry while Ignored items is open and after Escape.

The browser study demonstrates the choices. Fake clients exercise layout math and event sequences. Native font metrics, skin interactions, protected actions, host tab behavior and real server timing require the checks above.

## Acceptance evidence for DESIGN.md

For each adopted surface record the host, entry command, selected state, compact fallback, action owner and exit route. Capture normal and narrow widths at more than one UI scale in Classic Era and Forever. Exercise a long translation, missing dependency, empty result, repeated open and close, and reload with previous settings. Compare Preview with the real renderer and check zero opacity. Record untested cases explicitly. Update the shared contract only for behaviors that transfer across products.

## ThatThat discussion

The strongest shared candidate is **surface appearance and positioning**. Don’t Do That applies opacity to separate groups in Style.ApplySurface. KeepThat styles toast layers locally. SellThat tracks text and icons in Widgets.ApplyAppearance. Closest Vendor already isolates movement in Move.New. One contract could prevent a border surviving zero opacity or a cancelled move saving an anchor.

Start discussion with a common set of acceptance cases. If repeated fixes justify runtime code, compare a small embedded versioned library with independent implementations. An embedded helper could take frame references and callbacks from its caller. Each addon would own its saved values, migrations, click behavior and lifecycle. Test two shipped versions in either load order and a single-addon install.

A separately installed ThatThat would earn its cost if players need a shared runtime decision, such as arbitration when multiple addons queue notices at the same anchor. First reproduce that collision and agree which alerts may wait. A dependency adds failure modes at login and during upgrades. Keep auction math, search, routing, warning priority, test execution and profile ownership local. Existing Ace libraries already cover much of the configuration machinery.

No shared addon, library, migration or cross-addon change is authorized by this draft.

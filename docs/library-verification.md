# SellThat library integration evidence

## LibThatThat 21

SellThat 1.1.0 embeds [LibThatThat 1.0.21](https://github.com/NullStatBonus/wow-libthatthat/tree/v1.0.21) for issue 17.

Generate the files from a clean checkout of the tag with `python3 tools/embed.py <new directory> --revision 2868f3500c24a45bf3325809611cee1a9c581f17`. Copy the result over `SellThat/Libs` and do not edit it. G6.10 checks the inventory.

| Digest | SHA-256 |
|---|---|
| LTT | `dfe099cb028ce00de70d0a030cbb705d3908d2154b1603730e9826d5950b33a7` |
| Versions | `8535355b82169a5bf59e5ddbdcc804b3b48fff1e8215d6534cadc707aa2342d2` |
| Inventory | `a42bfa54a224a87bc031cebc9de283b06d3ab4285fc128165362113f6f87e587` |

- The Theme tab needs minor 21. With an older active library, SellThat shows its old controls and reads its old values. `tests/ct/test_theme_sharing.lua` covers both.
- Window controls and arrows use the shared glyphs. They came late in minor 21, so SellThat looks for the function and not for the number. With an older active copy it keeps its own gear. `tests/ct/test_window_glyphs.lua` covers both.
- Not checked in a live client: the Theme tab, and a shared theme with another addon.

## LibThatThat 20

SellThat 0.39.2 embeds [LibThatThat 1.0.20](https://github.com/NullStatBonus/wow-libthatthat/tree/v1.0.20) for old issue 126. The screens and boundaries in the minor 17 section below still apply.

Generate the files from a clean checkout of the tag with `python3 tools/embed.py <new directory> --revision b24279a64ba6f6690e9a47c4b396b2594da79d22`. Copy the result over `SellThat/Libs` and do not edit it. G6.10 checks the inventory.

| Digest | SHA-256 |
|---|---|
| LTT | `517cb28f823a4c9cbe41143477a0baf42ac516fd7bcdf32bcf44358af1716a6d` |
| Versions | `4f3fba414c6f6bfbf38d42e86d935787788c06b56e1a520778c67b8d2b9efd7f` |
| Inventory | `1fbcc9a9c718add13997dcd1d70d5907873da10a1a816e5062cb54d5a1841c58` |

- The minimum provider stays at minor 17. The embedded copy makes the active minor 20 or newer.
- From 1.1.0, SellThat passes no `rgb` or `popupRgb`. Popups take the window color from the style of their window.
- A test client once blocked `SetPropagateKeyboardInput` when the report opened for the first time in combat. The library copy came from another test addon. `tests/ct/test_popup_color.lua` covers this path.
- Not checked in a live client: the new popup colors, and mixed copies from several addons.

## LibThatThat 17

SellThat 0.35.1 follows the owner-approved interactive old issue 73 and old issue 112 review. LTT #50 governs presentation. The host keeps quotes, item eligibility, protected game actions, settings, profile storage and diagnostics. No SavedVariables migration is required.

| Audit | Shared surface and acceptance check |
|---|---|
| UX07 | Use `NewWindow`, `NewMove`, `NewPanel` and keyed navigation. Open Today from `/st`, change pages and move to the Auction House tab. Keep one active report and a compact page selector when narrow. |
| UX08 | Filter Sell, Buy to Resell and Buy to Vendor with `NewControl`. `NewList` owns row reuse and selection. Keep the selected item and scroll anchor through sorting and refresh. `NewDrawer` opens beside a wide list or over a compact one. Back restores the list. |
| UX14 | `NewSettingsWindow` renders native LTT pages, disclosure controls, integration status and the shared appearance editor. Preview the real controls with inert data. Open Profiles with one LTT confirmation per destructive action. Cancel changes nothing. Accept runs once. |
| UX15 | `NewCompanionWindow` hosts progress, a keyed list and fixed detail. Verify the merchant height bound. `NewConfirmation` accepts only the exact pending batch. A missing, rejected or throwing dialog cancels the batch. Two ordinary clicks cannot approve it. A failed constructor leaves no partial companion and a fresh open can recover. |
| UX16 | Compare Both, Vendors and Auction House via `NewSummaryCard` and `NewChart`, then Daily values via `NewDataTable`. Preserve signed amounts, missing days, known zeroes and selected date. Back preserves scope, period and scroll. |
| UX23 | Use public opacity controls. At zero background keep keyboard focus and selection visible. Vary icon, chart and text opacity independently of the fill. Check preview and live rows together. |
| UX26 | Shared panel, close control and progress show scan reminders and the action strip. Unknown totals use text. Cancellation clears progress without touching a trade. |
| UX29 | `NewSettingsLauncher` opens the same page as slash commands. Reopen after an injected page failure and Retry without changing settings. |
| UX33 | `NewWindow`, `NewMultiline` and `NewCopyWindow` keep a live filtered Log and a separate redacted snapshot. Check overlapping previews and Escape. A missing provider leaves a local explanation and no second renderer. |
| UX38 | Keep native Auction House tab registration and LibAHTab, minimap drag and compartment, bag anchors, game tooltips and the physical `SellThatActionBtn` macro target. LTT owns the adjacent addon controls. No private widget traversal. |

**Command boundary.** Minor 17 does not dispatch trading shortcuts. SellThat arms a handler on its own report frame only after deliberate item selection. Up, Down, Home, End and Page Up or Down change selection. Enter and Space invoke an eligible item action once. They cannot post or purchase. Verify chat, text entry, movement and modifier keys before and after typing. Dismiss focus with Escape, change page, hide the host and enter combat. Unrelated keys must pass through. Suppress commands while editing, with settings or Log open and in combat.

### Layout review for 0.35.1

The report rail keeps five stable destinations. Settings owns each page title. Scan options align with Price days needed, even though the four scan values come from a separate form. Open log, library details and Copy snapshot use separate commands. A filtered log uses the space remaining below search.

The layout tests open all 11 custom pages, compare actual editor widths and right edges, and reopen diagnostics through the shared controls. A one-line report and a longer export must retain their content and release text focus on close. See [plan verification](plan-verification.md) for the separate review of unresolved controls.

### Inventory and rollback

Use LTT `tools/embed.py` with the plain inventory and `--revision 793d01fd8cdda5ee18992f908873db8327a7e2f1`. Compare the staged Libs tree with the installation. Both manifests load LibStub before LTT and generated Versions. The package no longer includes AceGUI, AceConfig or CallbackHandler. Inspect About after startup and again after another addon loads. G6.10 checks the inventory and the presentation boundary.

| Digest | SHA-256 |
|---|---|
| LTT | `d51258ac28d82bf483713559b97efcb6ad5fbc38b5d70f5e6507382c282797e5` |
| Versions | `69600dab40b339b9760e3f0a719f10295526c8c8eea9e3abc92b01318b3227b0` |
| Inventory | `f27215fee17322da83cbd035e2644d136522323cea539cdfbb7632b9d0d8fcc7` |

The 0.35.1 runtime above is 382,215 bytes. Replace all installed development copies together. LibStub keeps the first equal minor loaded. Restart after replacing or restoring the complete packages.

### Earlier package measurements

These ZIP digests, size measurements and test counts describe the original comparison before the layout follow-up.

| Original package | SHA-256 |
|---|---|
| Local 0.35.0 review ZIP | `af259a558d415b2b35021c55df2d2802ebbc81286015e55ce146b9838948a081` |
| Local 0.34.0 rollback ZIP | `d215a95ed0d66689de47d7a8555c20c427231727fc478c00795a187f0af9c105` |

| Local package measurement | 0.34.0 · 68b862bf | 0.35.0 |
|---|---:|---:|
| ZIP files | 112 | 75 |
| ZIP bytes | 616,662 | 516,706 |
| Extracted bytes | 2,142,781 | 1,807,228 |
| Scripts loaded per client | 99 | 70 |
| Loaded script bytes | 2,115,053 | 1,785,817 |
| LTT runtime bytes | 296,261 | 374,810 |
| Host UI Lua lines | 9,262 | 7,351 |

Back up SavedVariables with the game closed. Replace the entire addon folder with the verified archive. For rollback restore the complete previous package. Never mix files from two installations.

### Focused verification for 0.35.0

CheckThat `6fe06ae5` with Era 71313 and Forever 71542 passed the targeted integration run (172/172), visual fixtures (14/14), transaction and recovery checks (116/116), widths 340, 580 and 940 (66/66), reporting flows (86/86) and minimap checks (2/2). Runs overlap. After fixing page return, the action and page tests passed in the CI simulator (18/18). The extracted ZIP passed the changed-quote test with both UI source trees (2/2). Separate probes passed both load orders with minor 16 (8/8), clean ZIP extraction (10/10) and full rollback (2/2).

Scrolling through 120 market entries in four-unit steps mounted at most seven rows for five visible on Era (1,167 positions) and eleven for nine on Forever (1,127 positions). Larger windows retained at most fifteen pooled rows. Check 365 days of Finance data against viewport height divided by 24, rounded up, plus two rows. These are bounds on widgets, not frame timing measurements.

**Live checks remain open.** Simulated layout uses inferred dimensions and fonts. The wheel fixture paints the new offset explicitly where CheckThat omits the scroll event. Verify the nested copy editor and pointer routing, focus, movement, provider layering, native drag and wheel input, Auctionator queries, payment and merchant receipts on both clients. See [plan status](plan-verification.md#sellthat-0350) before sharing any imports.

## Minor 16 review 73.5

The owner approved the [interactive Profiles review](mockups/st73-16.html)
for old issue 73
and old issue 112.
The working addon at `ac4c91f` matched the extracted
[minor 15 merchant package](#minor-15-review-734) before the upgrade.
The interaction inventory
still covers all eleven gallery examples. The Profiles findings here replace
the earlier Ace group and confirmation decisions.

### Minor 16 package

| Check | Result |
|---|---|
| [Tagged 1.0.16](https://github.com/NullStatBonus/wow-libthatthat/tree/617f688f80f56a14695883863dc699a361852948) | `617f688f80f56a14695883863dc699a361852948` |
| Runtime SHA-256 | `d2a926ea3f70381be3ff81cdb26c7b1aa0cf041cf6837fa1ac4f80b3d162dd43` |
| Generated Versions.lua SHA-256 | `c73fa3c700c6fbd91fea91e4676567d39d72a327611b9e311be23340c136ea96` |
| G6.10 library digest | `4bc1930694bdffb69e41027a8e83227a8e36c3027e06e6d34ac2b88b7ece3d6f` |
| `build/SellThat-LTT16-review.zip` | 112 files, 616662 bytes, SHA-256 `d215a95ed0d66689de47d7a8555c20c427231727fc478c00795a187f0af9c105` |

Both 0.34.0 manifests passed. All eight library inventory entries matched
before and after extraction. The extracted folder matched the addon byte
for byte. The [generator and licenses](../THIRD_PARTY.md) cover the
unchanged LibStub, Ace modules, MIT license and runtime. LibStub keeps
the first equal minor. About reports its version without claiming the
origin of externally loaded bytes.

### Profiles and UX-6

The Blizzard launcher and `/st settings` open Home. Sidebar, compact
picker, Alt + Up or Down, `/st profile`, `/st profiles`,
`/st settings profiles` and `/st settings advanced profiles` share the
same settings window. SellThat has no separate settings search or menu
for profiles. The Ignored items search only filters item rows.

`Settings.lua` passes the native profile snapshot and one operation to
[NewProfilesPage](https://github.com/NullStatBonus/wow-libthatthat/blob/617f688f80f56a14695883863dc699a361852948/docs/PROFILES.md).
The page owns all six rows and prompts. SellThat checks the active
character, profile binding and saved keys again before writing. There is
no second profile database. An unavailable page leaves Home and Advanced
usable. Advanced keeps Save As in an LTT text field. New starts with
Starter settings. Only Save As copies current settings to a new name.

CheckThat `6fe06ae56a15887ae3f1a9a58f0bd985a431e464` ran the following
checks on Classic Era 1.15.9.71313 and Forever 1.60.1.71542.

- `test_ltt_runtime` observed zero Ace opens. Each client recorded eight
  native operations and seven calls to ProfileChanged. Deleting the
  inactive profile left the active settings alone. Each approved switch,
  reset, copy or deletion generated one prompt. A repeated click had no
  effect. Invalid names, Cancel, Escape, close, navigation, loss of
  permission and changes of owner or active scope caused zero writes.
  Save As survived reload. The price history and ledger stayed intact.
- `test_profiles` rendered at 340, 580 and 940 units. Chromium hit the
  Switch button at all widths. Reset covered the underlying action and
  Cancel received the pointer. Escape restored the page. The HTML review
  passed 60 layout combinations with two languages, five account states
  and short and normal heights. Browser paint and text metrics remain
  approximations.
- Each client passed ten isolated load orders with reload and the
  Blizzard Accumulate helper. Both hosts ran alone and with the other
  runtime first and last. The new host also ran with equal 16 and a
  simulated later 17 registration in both orders. The old host alone
  opened Ace as a positive control. With 16 active it showed unavailable.
  All new-host runs had six shared rows and zero Ace opens.
- A separate 15-only load followed by live registration of 16 replaced
  the old shell on reopen. A synthetic two-character account survived
  15 → 16 → 15 → 16 with its assignments, settings, history and ledger.

Local checks passed for 24 unit test files, 139 policy tests and both
standard plans. Eight files exceeded CheckThat's five-minute limit during
the first run. The other 393 cases passed. All 116 cases in those eight
files passed with two workers, for 255 Era and 254 Forever passes in
total. All 18 performance tests and 14 visual scenarios passed.

Use the pinned toolkits and a private game font directory.

```sh
zip=build/SellThat-LTT16-review.zip
python3 -B "$LTT/tools/inventory.py" SellThat --package "$zip"
python3 -B "$LTT/tools/inventory.py" SellThat --verify "$zip"
make test check plan test-ct CT="$CT/tools/ct"
make visual CT="$CT/tools/ct" VISUAL_ARGS="--art $ART"
make visual-plan CT="$CT/tools/ct" VISUAL_ARGS="--art $ART"
```

The earlier [plan handoff limitations](plan-verification.md#sellthat-0340)
still apply. [LTT #74](https://github.com/NullStatBonus/wow-libthatthat/issues/74)
covers independent opacity. [#75](https://github.com/NullStatBonus/wow-libthatthat/issues/75)
covers registration and launchers. [#78](https://github.com/NullStatBonus/wow-libthatthat/issues/78)
now covers non-Profile actions. None requires a second profile manager.
No install or live run took place. Verify native keyboard input, appearance,
taint and saved settings on both clients with the [in-game checklist](design-integration.md#sellthat-checks-still-required-in-game).

## Minor 15 review 73.4

The owner approved [review 73.4](mockups/st73-15.html) on 2026-12-19 for
local implementation of old issue 73
and old issue 112.
The interaction inventory
records the decision for each of the eleven gallery examples. This is a
local review build. No game install or upstream library source changed.

### Package

The working addon on `feature/optional-browser-renderer` at `548ae61`
matched the extracted [minor 14 ZIP](#minor-14-review-733) before the
upgrade. Both review packages used SellThat 0.33.1. To roll back, use
`build/SellThat-LTT14-review.zip` and check the active minor separately.

| Check | Result |
|---|---|
| [Tagged 1.0.15](https://github.com/NullStatBonus/wow-libthatthat/tree/7936509d7dabb078616650c8dc34bce7d6d1af1f) | `7936509d7dabb078616650c8dc34bce7d6d1af1f` |
| Runtime SHA-256 | `822f363a827bfadc4c77bd6a4c52923537e980a40fbecab1ea79f55bebccc2ce` |
| Generated Versions.lua SHA-256 | `8b286cbaa5c13533b22b18ec3e78e85c6c660f1374ddb7eb564800ad9cb64344` |
| G6.10 library digest | `0cdfb11bc93c334b6b049f745e2589c6802deed7a2e31c8d3da8eca033e93190` |
| `build/SellThat-LTT15-review.zip` | 112 files, 614498 bytes, SHA-256 `31d29c5afb81eeee249d4c1d7a322a4892ae3728ed74128ef4b69d1f8f6c1e93` |
| `build/SellThat-0.34.0-review.zip` | 112 files, 614499 bytes, SHA-256 `2661641bb5b55bf9c21bd56c13f2179bcf755304180f9f3530dd8f2ebf6931a9` |
| `build/SellThat-0.34.0-merchant-review.zip` | 112 files, 614418 bytes, SHA-256 `14d5b59fc3e848f1cfebcd8953c76a3a3e6ef4ca1a52db29812e60695944e9bd` |

The first 0.34.0 package changed only the two TOC versions. The merchant
follow-up removed Recheck and clears the stopped-sale notice when the
player inspects a stack or starts another sale. All three packages passed
inventory verification.
The [plan checks](plan-verification.md#sellthat-0340) used the new version.

The [generator](../THIRD_PARTY.md) used the host's Ace modules. All eight
rows matched the host inventory, including the nested AceGUI dropdown
item base. The runtime and Versions.lua were the only changed library
files. LibStub and the MIT notice matched staging. Both manifests passed
69 entries. Inventory output matched before and after ZIP verification.
The extracted folder matched the working addon byte for byte.

Use the pinned LTT and CheckThat source directories for the following checks.

```sh
zip=build/SellThat-0.34.0-merchant-review.zip
python3 -B "$LTT/tools/inventory.py" SellThat --package "$zip"
python3 -B "$LTT/tools/inventory.py" SellThat --verify "$zip"
make test check plan test-ct CT="$CT/tools/ct"
make visual CT="$CT/tools/ct" VISUAL_ARGS="--art $ART"
make visual-plan CT="$CT/tools/ct" VISUAL_ARGS="--art $ART"
```

### Simulated clients

The installed skill bundle differed from source. CI uses the same
[CheckThat 1.6.0 review commit](https://github.com/NullStatBonus/wow-checkthat/pull/1036)
as the local checks, `6fe06ae56a15887ae3f1a9a58f0bd985a431e464`.
On both clients, the previous 1.5.0 simulator missed the child's
`OnHide` when the parent closed. A two-frame test reproduced the failure.
The pinned build passed that test and released the Ignored items tracker
when Settings closed.
All standard gates passed, including 24 unit test files, 139 policy tests
and both standard plan builds.

| Check | Era 1.15.9.71313 | Forever 1.60.1.71542 |
|---|---|---|
| Addon tests | 251 passed | 250 passed |
| Performance tests | 9 passed | 9 passed |
| Provider order and reload | 10 passed | 10 passed |
| Browser timeline | 6 passed | 6 passed |
| Rendered plan | 6 cards passed, handoff partial | 6 cards passed, handoff partial |
| Installed Auctionator replay | 359 passed the Lua checks. Strict UI source failed on resize. | 360 passed with the local Companion export. |

Each ZIP ran alone. Each then ran with the other runtime before and after
its own. The new consumer also ran with an equal 15 and a simulated 16
in both orders. The 16 case changes only LibStub registration. The tests
checked the embedded and active rows, Log, filtered preview, Escape, profile
edits and reload. A separate LuaJIT check copied a synthetic account through
14 → 15 → 14 → 15. It retained the profile name, zero and edited amounts,
false Auto-sell, absent budget, unknown field and history. Equal minors do
not establish provenance.

### Behavior and limitations

- **Log, UX-6, UX-9 and UX-10.** NewMultiline uses the window's scrollbar. Search and selection see redacted history. A refresh with identical text preserves a partial selection. Select all, attempted edits, keyboard navigation and both immutable NewCopyWindow scopes passed. The shared and native paths keep the 200 original records unless the player confirms Clear.
- **Report and merchant, UX-1 through UX-5 and UX-7.** NewProgress covers Quick Scan, Live, verification, vendor learning, refreshes and active Auctionator full scans. Tests checked known and unknown totals, Stop, timeout, error, resize, opacity, completion and return from Finance history. The merchant journey retained tab spacing, the last stack, fixed payout and cancellation. Both clients checked quote, quantity, listing withdrawal and unchanged balance with Auctionator.
- **Input, UX-8 and UX-9.** The Ignored items tracker yielded to chat and movement keys. Escape, redraw, close and combat released deliberate focus. The interactive review passed 78 layout combinations. Chromium checked 24 placements and click targets and captured eight translated footer views at both scales.
- **Upstream boundaries.** [LTT #79](https://github.com/NullStatBonus/wow-libthatthat/issues/79) and [#80](https://github.com/NullStatBonus/wow-libthatthat/issues/80) are integrated. [#74](https://github.com/NullStatBonus/wow-libthatthat/issues/74#issuecomment-7878697938) still covers the history panel background and progress label. History text follows text opacity. A zero background hides the progress track and fill. [#75](https://github.com/NullStatBonus/wow-libthatthat/issues/75) and [#78](https://github.com/NullStatBonus/wow-libthatthat/issues/78) still cover registered Profiles and confirmation.
- **Era browser exception.** [CheckThat #1048](https://github.com/NullStatBonus/wow-checkthat/issues/1048) reproduced without either addon. The Era view lacks the inherited HasBiaxalLayout method. The previous toolkit `be8e2ed6` passed a fresh live browser run. A diagnostic fixture that supplied the missing method passed the original Era recording on `6fe06ae5`. The standard strict run on that revision still fails. No fixture correction ships in SellThat.

**Native checks remain open on both clients.** Follow the [in-game checklist](design-integration.md#sellthat-checks-still-required-in-game) for real selection, clipboard, wheel, keyboard, layering, scan timing, coin artwork and merchant behavior. The [plan reviews](plan-verification.md) remain partial.

## Minor 14 review 73.3

On 2026-12-19 the owner approved the [interactive review](mockups/st73-14.html)
for old issue 73 and
old issue 112. The local
build uses SellThat 0.33.1 on `feature/optional-browser-renderer` at
`548ae61` with working changes. The last completed in-game review used
corrected minor 13. **Native verification of 14 is open.**

### Package and rollback

The release ZIP for 0.33.0 matched HEAD and contained minor 7. The previous
0.33.1 review ZIP contained [corrected minor 13](#corrected-minor-13-on-2026-12-19).
Its SHA-256 was `0c92ec090876ac1cb677187770fd76c416d196e3e253645b627e4b44da595110`.
Use that ZIP for rollback. Disable other newer providers before comparing
active minors. LibStub retains the first registration at an equal minor.
Only the packaged bytes have verified provenance.

The local `build/SellThat-LTT14-review.zip` contains 112 files and 605271
bytes. SHA-256 is `1bf8e5f73e621b233c4a855dd7a7f41f5a0ddfef97b4ec55c2c4cd8c94182714`.
The extracted addon matched the working addon byte for byte. The embedded
files matched the [pinned generator output](../THIRD_PARTY.md) at
`5de0f3eff1ec62d9abef9588ea747061f5dd2f89`. The eight inventory rows
include the nested AceGUI dropdown item base. G6.10 library digest is
`87db690f1697c32e5c90fc3398894576ce3457c4d9321ab52570c2597275e744`.

Run the following from the SellThat root with `LTT` pointing at the pinned
checkout. Keep the output separate from a release.

```sh
zip=build/SellThat-LTT14-review.zip
python3 -B "$LTT/tools/inventory.py" SellThat --package "$zip"
python3 -B "$LTT/tools/inventory.py" SellThat --verify "$zip"
make test check plan test-ct CT=../wow-checkthat/tools/ct
```

### Remaining shared controls

The LTT session confirmed these boundaries on minor 14. Keep one renderer
per surface. There are no direct AceGUI widget creations in SellThat.
`LogWindow.Copy` supplies AceGUI to `NewCopyWindow` as its public API requires.

| UX | SellThat site | Decision and upstream issue |
|---|---|---|
| 8, 9 | Widgets.Button, Twin.Draw, FinanceOverview.RenderCard | Removed the private texture walk. Shared buttons and cards keep their default states. Host opacity still controls owned surfaces and sparkline opacity remains separate. [LTT #74](https://github.com/NullStatBonus/wow-libthatthat/issues/74) |
| 6 | Settings.registerProfiles, registerLauncher | Keep AceConfigRegistry registration and the Blizzard launcher. NewSettingsWindow mounts the registered Profiles group. Core retains profile storage. [LTT #75](https://github.com/NullStatBonus/wow-libthatthat/issues/75#issuecomment-7876470771) |
| 6, 9 | Settings.registerProfiles | Copy, Delete and Reset use the registered Ace confirmation. Reset now passes its prompt in confirmText. Cancel kept the setting and Accept produced one reset in both simulations. [LTT #78](https://github.com/NullStatBonus/wow-libthatthat/issues/78#issuecomment-7876472033) |
| 9, 10 | LogWindow.sharedLog | Keep the inline Blizzard multiline editor. A copy preview has a separate snapshot and scope. [LTT #79](https://github.com/NullStatBonus/wow-libthatthat/issues/79) |
| 7, 9 | Report.New, View.DrawProgress | Keep the native progress bar for known totals and localized text for unknown totals. NewStatus supplies text and tone. [LTT #80](https://github.com/NullStatBonus/wow-libthatthat/issues/80) |

### Minor 14 verification

CheckThat source `be8e2ed6` simulated Era 1.15.9.71313 (11509) and
Forever 1.60.1.71542 (16001). Both rejected unsupported multiline and
progress kinds. Both mounted the registered Profiles pane. The registered
Reset button reproduced the missing-handler error before the fix.

The standard gates passed 24 unit test files, 139 policy checks, both
plan builds, 489 addon tests and 18 performance tests. The checkout advanced
to `258e6929` during verification. The Log alignment edit landed during
the full run. The final ZIP passed all 18 focused library tests on extraction.
These gates do not clear the [partial plan reviews](plan-verification.md).

| Minor 14 scope | Era | Forever | Evidence |
|---|---|---|---|
| UX-1 to UX-3, transaction safety | Pass | Pass | `test_action_status`, `test_ltt_items` and `test_merchant_sale` cover pending receipts, prices, profile changes and locks. |
| UX-4, local messages | Pass | Pass | `test_ltt_runtime` checks local coin icons, literal text and no outbound messages. |
| UX-5, merchant and auction hosts | Pass | Pass | `test_merchant_window` and the market replay cover docking, host tabs and close behavior. |
| UX-6, settings and profiles | Pass | Pass | `test_settings_draft` and `test_ltt_runtime` cover exact edits, Undo, registered Reset and profile scope. |
| UX-7 and UX-8, review and return | Pass | Pass | `test_geometry`, `test_finance` and `test_shared_controls` cover scroll, focus return and inactive sample actions. |
| UX-9, shared states | Partial | Partial | The translated footer, blocked actions and focus passed. Independent opacity awaits LTT #74. |
| UX-10, diagnostics | Pass | Pass | `test_libraries` and `test_ltt_runtime` cover the active provider, copy scopes, cancellation and retained events. |
| Native checks for all clauses | Unverified | Unverified | Use the [client checklist](design-integration.md#sellthat-checks-still-required-in-game). |

The load-order check staged a second provider immediately before or after
the embedded runtime in a temporary copy of `embeds.xml`. Both clients
passed all ten combinations. The old consumer ran alone and with 14 in
both orders. The updated consumer ran alone and with 13, 14 and a simulated
15 in both orders. The simulated 15 reused the 14 API with a later LibStub
registration. Each case opened seven pages, rejected a negative amount,
saved an exact amount and reloaded. The setting, false switch, absent
budget, unknown profile field and account history survived. This checks
the two addon versions independently.

After the last Log alignment edit, a separate LuaJIT check loaded the
two extracted ZIPs in the order 13 → 14 → 13 → 14. It copied a synthetic
account between clean loads of Core/Defaults. The named profile, zero
amount, subsequent 14225 copper amount, disabled Auto-sell, absent budget,
unknown field and login history survived. The same check repeated the ten
LibStub orders and verified the window and copy providers.

The interactive mock ran 102 layout cases across 340, 580 and 940 units,
two scales and 17 states. The separate CheckThat render ran 12 cases.
Chromium checked 24 placements and input targets, including both foreground
copy editors over Log at 100% and 75% scale. The merchant tab gaps measured
4, 4, 4 and 8 units. The footer test used five long German labels at 340
and 940 units with a 270-unit height. See the [browser procedure](design-integration.md)
and [limitations](plan-verification.md#browser-review).

The first 340 × 270 capture showed only part of the first history line.
The viewer centered the text in a 640-unit editor. Explicit top alignment
made three complete lines visible at both scales. All eight Log cases and
16 placement and input checks passed again after this change. The eight
footer captures matched the isolated top-alignment trial pixel for pixel.

The tests in `test_libraries` and `test_ltt_runtime` cover typed filters,
Tab and Shift+Tab, blocked actions, arrow wrapping, one dispatch, Escape,
combat, another window, stale confirmations and missing helpers. The action
tests check stale quotes on shared and fallback controls, restored prices,
single dispatch and pending merchant payment. No trade was made in game.

Chromium also opened the SellThat tab beside the four installed Auctionator
tabs on both clients. The browser and the recorded inputs passed with
Auctionator 359 on Era and 360 on Forever. The [market replay](design-integration.md#replay-installed-auctionator)
verified the quote, quantity, withdrawal and unchanged balance. Forever
used a local Companion export. CheckThat supplied the stock host and the
simulated auction responses. Missing art and estimated fonts still limit
visual checks. In particular the viewer substitutes glyphs for inline coins.

## Old issue 73, review 73.2

**Playtest complete.** The owner confirmed completion on 2026-12-19 after the Settings follow-up. Both clients had SellThat 0.33.1 with the corrected LTT 13. The table below records only specific results reported for each client. A general sign-off supplies no additional measurements, transaction receipts or CheckThat observations. The [CheckThat plan reviews](plan-verification.md) remain separate.

The owner approved the [functional SellThat review](mockups/st73-12.html) on 2026-12-19, including Settings, Profiles, Report, Finance, Merchant, local chat, Log and old issue 106, old issue 107 and old issue 108. The follow-up uses **Junk** for quality zero and native gold, silver and copper icons on displayed amounts. Command input examples and support exports use plain text. The subsequent collected-gear decision belongs to the separate Junk safety work.

The browser exercise used synthetic data at widths 340, 580 and 940, including short windows and long labels. It covered page navigation, three coin fields, rejection of 100 silver, Undo, Retry, profile actions, a Finance drawer, 17 stacks, filtered events and cancel or confirm. Each Settings page fit horizontally. The library reference and browser tests do not certify game rendering.

The integration issue tracks adoption under [LTT #1](https://github.com/NullStatBonus/wow-libthatthat/issues/1), [Settings #4](https://github.com/NullStatBonus/wow-libthatthat/issues/4) and [UX contract v1](https://github.com/NullStatBonus/wow-libthatthat/issues/50). The following paths are relative to `SellThat/`. The baseline is the local 0.33.0 ZIP. The current review embeds minor 13. SellThat checks method availability and retains compatible older helpers.

### Mounted components and ownership

| UX | File and entry point | Baseline and current behavior | Status and evidence on both simulated clients |
|---|---|---|---|
| 6, 9 | Core/Slash.Run, UI/Minimap, Settings.registerLauncher, S.Open | One NewSettingsWindow handles Home, aliases, compact navigation and IntegrationPages. Recovery stays in the shell. Basic frame only if the shared shell cannot mount. | Migrated. `test_ltt_runtime`, `test_shared_controls` passed page failure, Retry and no-edit navigation. |
| 6 | Settings.registerProfiles, S.ProfileChanged | Replaced the extra profile renderer with AceConfigRegistry at `args.profiles`. The registered path owns confirmation. Core owns storage and scope. | Migrated. `test_settings_draft` and `test_ltt_runtime` passed named and character scope, copy, reset, delete and Undo expiry. |
| 2, 6 | Settings.renderHome, sharedField, renderAdvanced, renderIgnored | NewChoiceCards, NewFieldRow, NewForm and NewTracker reuse the current strategy, limits, validation and ignored IDs. | Migrated. `test_shared_controls` and `test_ltt_runtime` passed denomination, range, invalid edit, stale input and Undo tests. |
| 5, 7, 8 | Settings.appearanceEditor, Window.build, Preview.Build | NewAppearanceEditor and NewMove bind host positions, picker, opacity and scaling. The host paints its selected color on its own texture. | Migrated. `test_libraries` and `test_report_parts` passed reload and the inert sample rows. |
| 2, 9 | Widgets.Button, Check, sharedMenu, Dropdown, MultiDropdown | NewControl supplies text, size, focus, disabled state and an indicator. The host binds the current action and maps stable numeric IDs. | Migrated. `test_shared_controls` and `test_geometry` passed pooled reuse, a second click, reset and actual Junk selection. |
| 7, 9 | Report.New, View.FitDetail, DrawToday, DrawFin, Widgets.List | NewPanel, NewScrollArea and NewScrollbar support Today, item detail, history and overflowing lists. | Migrated. `test_geometry`, `test_report_parts` and `test_shared_controls` passed extent changes, wheel limits and isolation. |
| 2, 7 | FinanceOverview.New, F.Series, F.Draw, Twin.New, Twin.Draw | NewSummaryCard, NewControl, NewChart, NewDrawer and NewDataTable keep scope, period, both series, signed daily rows and detail in Finance. | Migrated. `test_finance` and `test_shared_controls` passed gaps, signs, 7/30/90-day histories, selection, focus and recovery. |
| 2, 7 | Widgets.Chart, Report.DrawOpp, Merchant.drawDetail | NewChart draws passive sparks and interactive lines. Plot supplies existing price zones and reference guides. The merchant net chart has a vendor payout reference. There is no separate per-row merchant zone price. | Migrated. `test_shared_controls` passed guides, missing observations and passive sparks. |
| 3 | Report.New, Tooltip.Start, Overlay.paint, Core/Adapter_Tooltip | NewItemCue, NewStatus, ItemTooltips.Register at 20 and NewIconOverlay present current advice. Slot identity, Shift, hooks and the small mark target remain local. | Migrated. `test_ui` passed order, hide, recycle, combat defer, opacity and missing methods. |
| 1, 3 | Report.Sell, Core/Core, Integrations/KeepThat.AuctionLock | Every staging route checks the current stack, price, profile and active protection. The merchant requires explicit clearance from a loaded KeepThat. | Host-only. Eligibility and transactions stay in SellThat. `test_ltt_items` passed all four routes. See old issue 102. |
| 1, 7 | Libraries.Companion, Merchant.build, drawDetail, confirmBatch, Core/Merchant | NewCompanionWindow owns docking and list scrolling. NewConfirmation handles a pending batch. Totals, detail, visit state, verified payment and Buyback stay with the host. | Migrated. `test_merchant_window` and `test_merchant_sale` passed 17 stacks, five to three visible rows, offset clamping, tab changes, peer order, slot and protection rechecks. |
| 4, 10 | Core/Adapter.Print, VendorReceipt, Core/Slash.Handle | FormatChatLine gives one local prefix. Only validated item links and fixed currency textures receive markup. | Migrated. `test_ltt_runtime` and `test_merchant_sold` passed invalid content, literal pipes, confirmed receipts and zero outgoing chat. |
| 6, 10 | Core/Init.Log, Core/Slash.Run, LogWindow.Command, Refresh | NewLogger and NewWindow retain 200 strings. NewConfirmation guards clear. | Migrated. `test_ltt_runtime` passed early transfer, burst, reload, filter, delayed repaint, cancel, stale scope and continued recording. |
| 9, 10 | UI/LogWindow.Copy | NewCopyWindow previews support fields, library versions or allowlisted visible events. | Migrated with [LTT #69](https://github.com/NullStatBonus/wow-libthatthat/issues/69). Both simulated clients passed scope, focus, release, provider replacement and the [#71 overlap check](https://github.com/NullStatBonus/wow-libthatthat/issues/71). The owner confirmed the Era result separately. |
| 10 | Settings.renderAbout, Libraries.Rows, Libraries.Report | NewAbout, LibraryVersions and VersionReport report the active minor and retain only the embedded digest. | Migrated. `test_libraries` passed older or missing helpers and later registrations. |
| 5, 7, 8 | Window.build, View, SellBar.Anchor, SettingsPane.New, Preview.Toggle, Report.FinBody | The same report moves between the existing standalone and auction hosts. The compact sell bar follows Blizzard's frame. Samples use production rows without item actions. Variable heights, legacy carried balances and gap markers retain host renderers. | Host-only. A second shell or a uniform table would lose host parenting, slot behavior or data semantics. Geometry, keyboard, fallback and preview tests passed. |

### CheckThat browser review on 2026-12-19

The [format 2 plan](plan-verification.md#browser-review) passed 12 rendered
cards on the two simulated clients. All ten [timeline cases](design-integration.md#optional-browser-checks)
passed their Lua checks. Chromium found the foreground copy editor at its
center over Log and Settings for both previews at 100% and 75% scale. The
CheckThat switch appeared under Integrations. Neither integration switch
appeared on Advanced.

The original merchant buttons started at width 110. The simulator resized
the hosts and skipped the child resize callback. Sold covered 30 units of
Recheck. A separate RowCheck test reproduced the [CheckThat resize issue](https://github.com/NullStatBonus/wow-checkthat/issues/1035)
on both clients. SellThat now uses the same widths for construction and
placement. Chromium measured gaps of 4, 4, 4 and 8 units through Recheck
in that build. After its removal, Chromium measured three 4-unit gaps
between the remaining tabs on both clients. Selecting the last stack,
opening Sell All and cancelling passed again with zero sale requests.

On each client the browser selected stack 17, opened Sell All and cancelled.
The payout stayed fixed during scrolling and returned to the same position
after cancellation with details open. No sale request, receipt or sale
occurred. The fixture sets the scroll offset directly because the simulated
stock scroll frame lacks the wheel handler. The viewer substitutes symbols
for inline coin textures. These checks cannot confirm wheel input or native
artwork. No library files or game installations changed in this review.

The final checks passed 24 unit files, 39 acceptance checks, 477 addon
cases and 16 performance cases. Packaging, policy and both standard plan
replays passed. All eight offline checks passed. The separate handoff
reviews still report partial confidence.

### Installed Auctionator replay on 2026-12-19

The [private market replay](design-integration.md#replay-installed-auctionator)
passed in Chromium and from the recorded browser input on both clients.
Auctionator 360 on Forever processed 5,795 unique items from a Companion
export with 216,706 daily prices. Each current price and listed quantity
formed one simulated tier. Quick Scan checked 16 items and showed 9 deals.
Auctionator 359 on Era used two simulated Silk Cloth lots. Quick Scan
checked one item and showed no deals. Both tests verified the DB callback,
the quote, the quantity at the lowest price and the empty search after
withdrawal. The simulated balance stayed unchanged.

The automatic vendor search exceeded CheckThat's timer limit with the
Forever export. Reading today's local price before merging histories fixed
the failure. The same test with 5,800 items and 40 days of overlapping
history passed on both clients. This measures simulated script work.
The full run passed 477 addon cases and 18 performance cases. Saved data
for 8,000 items stayed below 2 MB at both 30 and 90 days on both clients.

The initial standalone runs reproduced [CheckThat #1037](https://github.com/NullStatBonus/wow-checkthat/issues/1037).
RowCheck confirmed that `AuctionCategories` was missing on both clients.
Commit `752ec83a` fixed that isolated check. The local CheckThat checkout
also had pending auction window changes. With these changes, both clients
displayed Shopping, Selling, Cancelling and Auctionator alongside SellThat.
Chromium entered through SellThat's auction tab and ran Quick Scan with
the same results. No test supplied a replacement window or tab.

Confidence remains partial. The test supplies normalized scan data and the
completion event. CheckThat supplied default item data on Forever and
substituted symbols for inline coins. The replay does not verify native
tabs, artwork, server delivery of full scans or real orders.

### Settings follow-up on 2026-12-19

The Era playtest identified a duplicate integration switch under Advanced. The previous package rendered **Enable KeepThat** there. **Enable CheckThat** appeared only under Integrations. Both switches now appear only on their respective integration pages. Advanced starts its buying rules with Price reference. No saved preference changed.

The updated `test_settings_draft` failed on both simulated clients before the fix and passed afterward. It clicks each integration switch, verifies the saved status and checks that both rows disappear on Advanced. A separate scan of the extracted package found neither label on Advanced across 12 transitions using the sidebar and compact picker on Era and Forever. The HTML review passed at 340, 580 and 940 pixels.

Only `UI/Settings.lua` changed inside the addon. The full unit, acceptance, package, policy, simulated client and plan checks passed. Both clients received all 112 files from `build/SellThat-LTT13-integrations-review.zip`. Both backups matched the previous package. ZIP SHA-256 is `0c92ec090876ac1cb677187770fd76c416d196e3e253645b627e4b44da595110`.

### Corrected minor 13 on 2026-12-19

The revised [v1.0.13 tag](https://github.com/NullStatBonus/wow-libthatthat/tree/32a6b46a4c5192a458d849439b776d1e16e9c8ab) includes [PR #72](https://github.com/NullStatBonus/wow-libthatthat/pull/72). The [runtime and generated inventory](../THIRD_PARTY.md#embedded-presentation-libraries) are the only changed files in the extracted 112-file addon. The MIT notice and LibStub match upstream. SellThat keeps the same constructors. LTT owns the window order and input handling.

Both installs matched the corrected runtime hash. The other installed copy came from KeepThat minor 6. The player reported the windows looked good on Classic Era. Individual Forever overlap, scale and clipboard results were not recorded for the corrected build.

`build/SellThat-LTT13-stacking-review.zip` contains 598429 bytes. SHA-256 is `6672c75e2d2df884e955b73c0f6499912382020c2442836f4f20f460a88df566`. The G6.10 digest is `1e4a40e07d477ce886ec54304288a328bde760fef2303a9cd059a8d50922df49`. The extracted package passed 36 focused library, Log and Junk checks plus four overlap cases. The 20 compatibility and rollback checks passed with minor 12, corrected 13 and a simulated 14.

**Before native testing**, check each embedded copy, including test addons. Replace original minor 13 copies with the corrected build and reload. Both revisions report 13 and LibStub keeps the first equal minor. The revised runtime SHA-256 starts with `dcc6b0ba1615`. The original starts with `5f055c1b040e`. About reports the source of SellThat's embedded file. A matching active minor cannot identify another addon's bytes.

**Simulation and browser.** The [overlap test](../tests/visual/test_log.lua) failed on the previous embed at both 100% and 75% on Era and Forever. All four cases passed after replacement. The preview covered the underlying controls. The editor received input at the Log close icon. Escape preserved the search and scroll position. Clear and Cancel retained the history. In Chromium, removing the underlying Settings and Log elements changed zero interior pixels across eight previews. Missing game assets and fonts still limit fidelity.

Separate tests used KeepThat `e6b040f` in both load orders on both clients. They passed simultaneous copies, selection, close in either order, stale Escape, merchant protection and refocus. At both scales a wheel event scrolled the preview while the Log offset stayed at 47. A drag brought the preview above the other export. The Clear confirmation received input over both.

CheckThat 1.6.0 from the local checkout ran the gates. The installed skill bundles differed from the checkout in `tools/visual/observe.cjs` and `tests/fake_recorded.lua`. The installed tool and checkout produced identical SellThat overlap scenes. The [CheckThat #1033](https://github.com/NullStatBonus/wow-checkthat/issues/1033) reproduction now records three scenes. All 12 Chromium samples agreed with simulated mouse focus in both toolkits, green then red then green. Native clipboard and [window checks](design-integration.md#sellthat-checks-still-required-in-game) remain open.

The corrected build passed `make test` (24 files and 39 acceptance checks), `make check` (packaging, 61 policy tests and 139 evaluations), `make test-ct` (475 addon and 16 performance cases), `make plan` (both replays and eight offline checks) and `make visual` (six cases). The existing version 1 plans and their [handoff status](plan-verification.md) are unchanged.

### Original minor 13 review on 2026-12-19

The [1.0.13 runtime](https://github.com/NullStatBonus/wow-libthatthat/tree/2f134876c3e10f1308cb80b729d19cb8da3403a6) matches the upstream manifest. LibStub and the MIT notice stayed unchanged. The runtime SHA-256 is `5f055c1b040e5d0e611de763d227fc3670bdb78d1f1ddac42200c93fe639db18`. The regenerated Versions.lua SHA-256 is `db3dfbc8360ff7c4f6773f5ea1c146b8d704fe1e98e3d5c95a77e3173f3109d1`. The G6.10 digest is `9a00709e28d7cfffb67ef7e0ca55109b29abfec297d445e90c9183b4bf6337cf`.

SellThat uses the default Raised Steel style. Log keeps NewWindow and the five shared footer actions. Each copy request closes the previous controller and checks the active provider. A profile change releases the preview and cancels a pending clear. Older helpers retain their previous behavior. A missing helper uses the native fallback. SellThat leaves the pooled Ace editor and private frame alone.

**Offline.** On both clients, `test_ltt_runtime` checked the wrapped footer at 340 × 270 and 0.75 scale, filter scope, incoming events, Escape, scroll return and cancel. `test_libraries` exercised late registration, incomplete helpers, About, compact Profiles and reuse of an unrelated Ace button. `test_shared_controls` covered selection, disabled state and opacity after zero and repeated redraws. `test_ltt_items` rechecked old issue 102 when a stack became protected before Stage next.

The extracted package passed 66 focused checks. All 20 load order and rollback cases passed with the previous and current hosts, including an equal minor, an older copy and a simulated minor 14. The latter reuses the minor 13 implementation. The fixtures preserved edited, false, zero, missing and unknown values and history across reload. Additional checks used KeepThat `e6b040f` with minor 12, including both load orders. They covered independent copy owners, multiline Unicode, replacement, release, staged items and merchant protection.

The ZIP grew from 594692 to 597773 bytes. Core/Adapter grew from 445 to 447 lines, UI/Widgets from 798 to 800 and UI/LogWindow from 354 to 363. UI/Libraries stayed at 82. After ten warmup redraws, 100 Home redraws with collection paused averaged 0.427 to 0.431 ms and 121.8 to 120.5 KiB on Era. Forever averaged 0.417 to 0.426 ms and 121.0 to 121.4 KiB. These are samples from the simulated clients.

`make test` passed 24 test files and 39 acceptance checks. `make check` passed packaging, calculator isolation, 61 policy tests and 139 evaluations. `make test-ct` passed 475 addon and 16 performance tests. `make plan` passed both replays and eight offline checks. Separate [plan handoff reviews](plan-verification.md) remain partial.

**Installation and native results.** Both installations matched all 112 files in the review ZIP. Both backups matched all 112 files from the preceding package. The new ZIP SHA-256 is `027cc96d57e7b3cc3bac1dafed43e0e9365b7351c459e88a5916e67f2ed11065`. Saved variables stayed in place.

Forever About showed SellThat 0.33.1 and Embedded 13, Active 13. With Auto-sell off, the player confirmed the three ordinary Junk stacks appeared in Junk. Payment was tested only in simulation. Both Log previews matched the shared window style. Escape returned to the filtered Log. The owner deferred native Era checks. Native clipboard byte comparison and combat checks remain open.

**Original overlap defect.** On Forever the Log close icon and scroll arrow appeared over Support summary with Settings open. The simulated editor received input at the covered button despite the paint defect. This prompted independent tests for [LTT #71](https://github.com/NullStatBonus/wow-libthatthat/issues/71) and [CheckThat #1033](https://github.com/NullStatBonus/wow-checkthat/issues/1033).

### Minor 12 native playtest on 2026-12-19

Both clients received the 0.33.1 review package with minor 12. The player checked WoW Forever after a reload. About showed 0.33.1, Embedded 12 and Active 12. The Finance chart fit. Back returned from a day with activity to the same filters and scroll position.

The player reported two Settings defects. The header showed a generic coin. Undo left the edited amount visible after one arrow click from 50 to 51 silver or from 0 to 1 copper. Both simulations reproduced the stale display when a text change arrived after the redraw. The stored value had reverted. The timing of that event in WoW is unconfirmed.

The second review package changes only `UI/Settings.lua`. It passes the addon icon to the shared window and asks the restored fields to discard their drafts. Both clients received the same files. Eight targeted checks passed on the extracted package, including preservation of an unrelated draft. The package SHA-256 is `19a3bafa512501e1dcd74064cae17b2bfb62f4d27b4991dd1a98fde899bdc5de`.

After the next reload, the player confirmed that the header icon matched on Forever. Undo returned the display to 50 silver and 0 copper after each arrow test. The save written during that reload contained 5000 copper for profit per stack, the new login entry and no SellThat error entries since login.

On Forever, the companion opened on Junk with Auto-sell off. Closing SellThat left the merchant open. The player found Burnt Cloak in Held with **Hold for rebound**. Enabling appearance gear did not change the result. The merchant investigation reproduced the posting hint from the price history and the merchant lock with simulated collection.

The third review package changes only `Core/Merchant.lua` from the second. Both clients received the 112 verified files. Its SHA-256 is `9db6eb72131c4e9b58fca266b7d282f94998607c8c9b1f500f62112e85372461`. Ten appearance checks passed against the extracted files.

After the third package loaded, the Forever save confirmed Auto-sell off, Include appearance gear on and KeepThat on. The player found the same Burnt Cloak in Junk. This verifies the eligibility change. A sale and payment were outside this check.

On Forever the player confirmed a single chat prefix, filtering for `login`, previewing visible events and retaining the history after Clear and Cancel. Both **Visible events** and **Support summary** looked different from the Log. A trace of both actions in the extracted package on both simulated clients showed `NewCopyWindow` creating an AceGUI Frame and MultiLineEditBox. Neither used SellThat's native fallback. [LTT #69](https://github.com/NullStatBonus/wow-libthatthat/issues/69) tracks this shared presentation gap. SellThat keeps one shared copy path. The owner deferred native Classic Era testing.

A separate simulated first open during combat recorded 12 keyboard propagation calls on Report, four on Advanced and one on Log in each client. The simulation records attempted calls. It cannot establish whether WoW blocked them. An earlier blocked action predates these packages. Native combat remains unverified.

### Contract results

The results below apply to the tested behavior. A passing offline test does not establish a native result. Suggested checks in the native column identify gaps in the detailed record for future regression tests.

| Clause | Classic Era 11509 offline | WoW Forever 16001 offline | Native result for each client |
|---|---|---|---|
| UX-1 | Pass, pending batch and observed sales separate | Pass, delayed bag and payment updates reconciled | Unverified. Check an actual cancel and receipt. |
| UX-2 | Pass, 1 gold 42 silver 25 copper saved as 14225 | Pass, same edit and exact signed ledger rows | Forever coin display and arrow edits passed. Tab order and Era remain open. |
| UX-3 | Pass, changed mark or profile stopped staging | Pass, both load orders stopped staging | Unverified. Check live Shift, slot reuse and combat. |
| UX-4 | Pass, local receipts and mute | Pass, no outbound chat | Unverified. Check repeated merchant refreshes. No sound option added. |
| UX-5 | Pass, coexisting panels and close | Pass, one slot and no space | Forever opened on Junk and closed independently. Check competing windows, scale and Era. |
| UX-6 | Pass, mode, scope, new profile and invalid edits | Pass, reload, Undo and retained history | Forever Settings icon and both Undo checks passed on retest. Check Profiles and Era. |
| UX-7 | Pass, docking, scrolling and drawer return | Pass, resizing, filter and selection retained | Forever Finance chart and Back passed. Check wheel over rows, focus return and Era. |
| UX-8 | Pass, sample rows cannot trade | Pass, sample actions disabled | Unverified. Interrupt twice, switch profile, press Escape and reopen. |
| UX-9 | Pass, compact pages, zero opacity and overlap | Pass, keyboard, long labels and overlap | Era overlap looked good on corrected 13. Retest Forever. Check grayscale, short screens and scale extremes. |
| UX-10 | Pass for chat, history and replay. Handoff unverified | Pass for chat, history and replay. Handoff unverified | Forever chat, filtering, preview content and Cancel passed. Check the live tab, server response, invoice and Era. |

### Minor 12 package and regression checks

The [minor 12 runtime](https://github.com/NullStatBonus/wow-libthatthat/tree/c29cbf81587cf04475aa098e9bb1f8f3fbab5b09) and MIT license match upstream byte for byte. Runtime SHA-256 is `2834d4e826bfec49f652c3c6bb7cd9cff872112a1d0e35eea0377be5317f3467`. Host-generated Versions.lua SHA-256 is `b1f950a18a937c01af3b0544626fb3d054c4bf50d12d5a0566087e051e130198`. Both TOCs load embeds.xml first. LibStub, LTT and Versions.lua occur once in that order.

The review ZIP contains the same 112 file paths as the previous ZIP. Each extracted file matched staging. No release-check addon, tests, samples or personal data were packaged. The previous ZIP was 574399 bytes. The first review ZIP was 594522 bytes and passed 20 checks for libraries, quality zero and collected gear. The second review ZIP was 594627 bytes. The third is 594692 bytes.

The temporary load-order fixtures ran the previous consumer alone and with minor 12 in either order. The new consumer ran alone and with 7, 12 and a simulated 13 in either order. The 13 registration reuses the public implementation of 12. All 20 cases passed. They retained false, zero, missing, unknown and edited values and historical strings across reload. Real KeepThat at `e6b040f` passed 12 staging and four merchant cases across both clients and load orders. The merchant cycle test uses a separate registered companion. KeepThat supplies the protection decision.

Adapter line counts before and after were 423 to 445 for Core/Adapter, 97 to 126 for Adapter_Tooltip, 71 to 82 for UI/Libraries, 783 to 798 for Widgets and 1904 to 1929 for Settings. Shared field inputs and surface fills no longer receive private edits. Native fallback input fields remain local. The host reads returned action handles for About, strategy selection, diagnostics and confirmation. The logger accepts account strings. CheckThat retains separate facts and numeric probe clocks.

For each extracted package the fake client opened Home, warmed ten times, collected garbage, then paused collection for 100 redraws. Mean Lua CPU time in this run changed from 0.507 to 0.445 ms on Era and 0.460 to 0.433 ms on Forever. Allocation per redraw changed from 147.6 to 121.4 KiB and 147.9 to 121.4 KiB respectively. Timing varies with host load. These figures cannot establish in-game frame cost.

Local gates passed on the third review package source. `make test` ran 24 files and 39 acceptance checks. `make check` passed packaging, calculator isolation, 61 policy tests and 139 policy evaluations. `make test-ct` passed 461 addon and 16 performance tests. `make plan` compiled and replayed both plans with 8 foundation offline checks. The separate `ct check-plan` reviews returned unverified on both clients.

See [plan verification](plan-verification.md) for both reviews and simulator limits. Live verification and external issue follow-up remain open. Keep the prior package available for rollback. Replace the addon directory only and preserve saved variables.

## Historical results of old issue 73 for minor 7

The previous package embedded the [shared controls from LibThatThat 1.0.7](https://github.com/NullStatBonus/wow-libthatthat/tree/06e198c875420d309f4d92053410b2b1fa3543a3). The upstream manifest verified the runtime, LibStub and MIT notice. LibStub still loads first. The [host inventory](../SellThat/Libs/LibThatThat-1.0/Versions.lua) comes from `python3 tools/library_pins.py`. The G6.10 package digest is `0e81a1b24d60b606046a5bfe6fe2f466ee316f712d35ab38ca67cf39b9220040`.

### Offline results

Era and Forever fixtures checked About and the diagnostic copy with matching and newer active minors. The load-order probe registered minor 8 before and after the embed. The active minor can change while the embedded revision and digest stay fixed.

```text
LibThatThat-1.0 | Embedded 7 · Active 7 · Matching · Embedded source 06e198c87542
LibThatThat-1.0 embedded=7 active=7 status=matching embeddedRevision=06e198c875420d309f4d92053410b2b1fa3543a3 embeddedSHA256=f4eda72841e5e593a4565fb21df0c31d2959b66349ae12f99ec369ce40833226 activeSource=unknown
```

Both clients exercised left and right docking, limited space, cycling with a second companion, recovery and reuse across visits. The 17-stack fixture reached the last row, preserved the offset on refresh, resized between five and three visible rows, clamped after removal and reset on tab change. The selection contained 16 unlocked stacks across two item IDs. No sale ran during navigation.

LibStub keeps the first copy at an equal minor. Update earlier minor 4 embeds together. A matching minor alone cannot establish active source identity. Tests covered the native fallback with minor 3 and an earlier minor 4 controller without scrolling.

### Review 73.1

The approved review covers settings, Finance, report interactions, merchant confirmations and the log. The report retains its draggable host for saved position, scale and auction embedding. The Finance overview lives inside that report. Full history retains the detailed balance graph and variable-height rows. Settings use the shared window with host page renderers, including provider information and profiles. The native checkbox remains available when shared field rows are unavailable. The log searches visible entries and copies the complete snapshot.

The compact fixture opened every settings page at 340 × 300 and preserved false, zero and an unknown nested key. The money fixture changed only silver, checked atomic Undo and rejected invalid edits. Both clients fell back to native settings and full history when the settings constructor failed and the drawer was missing. A rollback simulation opened the previous package with minor 7 registered before login on both clients. To roll back, restore the previous addon directory including its library pin and opener together, then reload. Keep SavedVariables intact.

Across 100 warm Home redraws per simulated client with collection paused, mean CPU time changed from 1.39–1.41 ms to 1.46–1.49 ms per redraw. Allocation changed from 242–244 to 297 KiB per redraw. This measures temporary allocations, not retained memory. The same compressed playtest file set plus the new Finance module grew from 506,279 to 549,975 bytes. These measurements exclude the local icon and are specific to the offline runner.

The first live screenshots showed missing dropdown glyphs and two disabled scrollbars on a three-row Cash flow table. SellThat draws directional indicators independently of font coverage. The simulated clients checked the period label after a menu selection, zero bars for short detail, one bar with a fixed total for 30 daily rows and zero again after returning to Cash flow.

Finance now uses three source cards and the same navigation as other pages. At 420 × 300 and 820 × 700, the client fixtures checked the compact menu, sidebar, in-place detail page and Back action. They also checked returning to the previous filter and scroll offset.

### Live checks still open

- [ ] Recheck the page, character and period arrows and the Cash flow and Daily values scrollbars in game.

- [ ] Check Settings and Finance at normal and low scale with long translations, short screens, keyboard focus, Escape and Back from full-column details.
- [ ] Check the move preview, Cancel, Done, report position, search and copy, and coexistence with other addons. Confirm native refresh cost and memory use.

- [ ] In each client, use the wheel and drag the scrollbar to the last stack. Check the fixed headers, details, totals and confirmation.
- [ ] Change UI scale and move the merchant near each screen edge. Check docking, height, clipping and recovery when space returns.
- [ ] Load another registered companion in both addon orders. Cycle between windows, close one, and reopen the merchant. Check About and copy diagnostics in each order.

## Historical offline results for old issue 67

Compared the old PR 68 package with the old issue 67 build using the same CheckThat market fixture on Era and Forever. The fixture uses 20 Silk Cloth, five resale items, faction fees, 30 days of prices and a three-unit purchase limit. Both builds showed Today with “Meets your profit goals”. All six item IDs, trade types and projections matched. Silk Cloth projected 189,680 copper. Each resale item projected 4,400 copper with a 500 basis point cut.

The following text came from the expanded About rows and the corresponding library export. Both clients reported the same library inventory. No player identifiers or log entries are included.

```text
LibThatThat-1.0 | Embedded 3 · Active 3 · Matching · Embedded source c6e8cb9606cd
CallbackHandler-1.0 | Embedded 8 · Active 8 · Matching · Embedded source ac3d1225037e
AceGUI-3.0 | Embedded 71 · Active 71 · Matching · Embedded source ac3d1225037e
AceConfigRegistry-3.0 | Embedded 22 · Active 22 · Matching · Embedded source ac3d1225037e
AceConfigCmd-3.0 | Embedded 14 · Active 14 · Matching · Embedded source ac3d1225037e
AceConfigDialog-3.0 | Embedded 93 · Active 93 · Matching · Embedded source ac3d1225037e
AceConfig-3.0 | Embedded 3 · Active 3 · Matching · Embedded source ac3d1225037e

SellThat 0.24.0
LibThatThat-1.0 embedded=3 active=3 status=matching embeddedRevision=c6e8cb9606cdd91ae86f14063546a35e83c23609 embeddedSHA256=1d75c56163e499d6c42df2c1ea6cb0e2d524bd458d46c8bd050141fc263587d5 activeSource=unknown
CallbackHandler-1.0 embedded=8 active=8 status=matching embeddedRevision=ac3d1225037e0dc74e025a72342c0f7824aae147 embeddedSHA256=24f7342068e0d1b8d38ee1b8c7ceeea625bea079a01f0222e341660c7b104432 activeSource=unknown
AceGUI-3.0 embedded=71 active=71 status=matching embeddedRevision=ac3d1225037e0dc74e025a72342c0f7824aae147 embeddedSHA256=3e67dead580af45abbdfdef8dd7afa3f7dddb77a6d0beaef192410101785fd01 activeSource=unknown
AceConfigRegistry-3.0 embedded=22 active=22 status=matching embeddedRevision=ac3d1225037e0dc74e025a72342c0f7824aae147 embeddedSHA256=283d4d4e82fed2eff7a440daf0b70cabf77ce2307f642b3e28493eff33dd1578 activeSource=unknown
AceConfigCmd-3.0 embedded=14 active=14 status=matching embeddedRevision=ac3d1225037e0dc74e025a72342c0f7824aae147 embeddedSHA256=2113762166c39bb2b3e0d6ad8cabf74b9af9b9347d1e708e61dfa1efe0aa752e activeSource=unknown
AceConfigDialog-3.0 embedded=93 active=93 status=matching embeddedRevision=ac3d1225037e0dc74e025a72342c0f7824aae147 embeddedSHA256=cd2d55ad034759e7ee8ae7d1d8777c2df5c9174d4b916d1d551494e47bc2d122 activeSource=unknown
AceConfig-3.0 embedded=3 active=3 status=matching embeddedRevision=ac3d1225037e0dc74e025a72342c0f7824aae147 embeddedSHA256=d91b044415355377a9a9b4b9ed331afc1ce837298e7dc0d4cac4a87c2982014b activeSource=unknown
```

Both client simulations opened the report with a synthetic minor 8 provider loaded before and after the embedded runtime. A separate test reopened About after a newer AceConfig registration. A missing helper and missing nested module exercised the native copy fallback. The shared copy window retained its text across a simulated edit, live refresh and Clear. Tests dispatched click, drag and Escape handlers, checked a long label at scales 0.75, 1 and 1.25, and checked saved opacity after reload.

The addon changes outside Libs add 338 lines and remove 26 against old PR 68, including translations. The runtime and MIT notice add 22,811 bytes. Generated metadata adds 1,231 bytes. A local LuaJIT loop averaged 1.8 microseconds per seven-module report over 10,000 calls after 100 warmups with synthetic registrations. This measures report generation only.

## Historical rollback for old issue 67

Replace the whole SellThat directory with the previous package and reload. Keep the saved variables. The previous package had no LibThatThat pin. In both fake clients it reopened with the previous profile settings alone and with a newer provider still present. A LuaJIT round trip through both versions of Defaults retained the same profile, saved opacity, profit threshold and extra position field.

## Live checks still open

CheckThat does not draw the game. Capture matching screenshots in both clients at the same scale, inventory and scan. Compare Today, selected price history, Finance, expanded About and the copy window. Check text wrapping, drag and lock, keyboard copy and Escape with and without competing libraries. Repeat after restoring the previous package.

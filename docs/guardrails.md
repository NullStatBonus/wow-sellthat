# SellThat — Guardrails for prototypes p11–p13

The prototypes and `tools/score.py` are not in this repository.

Written 2026-12-07, before any p11–p13 code, from the ten prototypes (`docs/prototype-scores.md`, each `DESIGN-NOTES.md`), the p05 performance defect (`docs/handoff.md`) and the fixes made for it. `AGENTS.md` still applies in full; this file adds to it. Each guardrail names its check. **Gate** = automated and blocking (`tools/score.py`, `make`). **Review** = checked by reading, listed in the prototype's `DESIGN-NOTES.md` under "Guardrails".

## Why these exist

| What happened | Lesson |
| --- | --- |
| p05 won on points and stuttered in game: a GetItemInfo storm over 8,000 scan items fed a 1 s refresh loop. The scorecard had no performance check. | Measure cost before choosing. Scan-scale work is a gate, not a review. |
| p08 passed 34 ct tests and 563 unit checks, and only the unseen holdout found its missing 15% worst-case cut. | Builders' own tests are not proof. Keep unseen checks. |
| `tests/ct/test_flow.lua` nested `Database` under `API`, so `Auctionator.Database.db` was never read in any test. The scan-universe path had no coverage. | A mock must be shown to reach the path it claims to test. |
| The installed `ct` (1.1.2, ctx_api 1) was older than the stamp (ctx_api 3); 27 ct tests failed for tooling reasons. | Check the toolkit against the stamp before reading a test result. |
| Every prototype guessed Auctionator internals and Blizzard return tuples (`GetInboxInvoiceInfo` in three orders). None ran in game. | A fake encodes an assumption. Unprobed behavior stays behind a guard with a fallback, and is labeled. |
| Four prototypes valued flips at the vendor price and overstated profit. Five invented their own rounding helpers. | Money stays in Rules; new helpers go through spec → oracle → Rules → mutate. |
| The functional-only UI was poor: top-10 text lists, no icons, no scroll. | UX comes from the Codex design (`docs/ux-design.md`), built with standard controls. |

## G1 Performance (Gate: `tests/perf` in `ct test`, both clients)

1. **No item data for the scan universe.** Never call GetItemInfo, `C_Item.RequestLoadItemDataByID` or tooltip reads for an item that is only a flip candidate. Use `GetItemInfoInstant` (no server load) for icon and class; ask item data only for bag items, plan picks and rows on screen.
2. **Item-data events are filtered.** `GET_ITEM_INFO_RECEIVED` and `ITEM_DATA_LOAD_RESULT` refresh only when the item is watched (bags, plan, visible rows), and only the affected view.
3. **Sweeps are chunked and single-flight.** At most 400 rated items per frame, and 100 once Buy works. The first look compares at most 1,600 prices per frame. A sweep request during a sweep sets a dirty flag and runs once more at the end. A finished full scan restarts it. New evidence for single items never starts a sweep (#48). A failing chunk ends the sweep and logs; it never leaves the sweep locked.
4. **Flip rows are built in the sweep and cached.** `scanSet` holds qualifying IDs only. A refresh recomputes the bag rows; a flip-setting change re-sweeps.
5. **Every event is debounced** and refreshes the smallest model part it touches. `PLAYER_MONEY` work is O(1). No refresh from `OnUpdate`.
6. **Charts redraw on data change only**, with a hard cap on points drawn (sparkline ≤ 30, gold graph ≤ 120 per series) and pooled textures.
7. **Saved variables are bounded.** Gate `tests/size` (`make test-size`): 30 days of prices for 8,000 items stay under 2 MB as written. Today's `SellThat/` measures about 5 MB (flat `{day, copper, …}` per item for the whole universe), so it fails. Trends need history for the whole scan universe (only qualifying items would never be found), so the fix is compact storage (for example base day plus a copper list, history no longer than `windowDays + maxAgeDays`) or Auctionator's own history once the probe confirms it (p02), not fewer items. Gold history: one point per character per day, 365 days. Money events: daily totals per source after 7 days.
8. **Login and AH open are cheap.** No full replay or audit at login; `/st audit` runs on demand and in chunks.
9. Gate scenario (extend `tests/perf`): 8,000 scan items, 2,000 uncached, item-info events, two `RegisterForDBUpdate` calls, one late item arrival, a bag change, a settings change, opening the AH tab and scrolling the list. Assert: ≤ 2 full refreshes per sweep, no item data for flip-only items, chunked sweep, flip rows reused on a bag change, list frames ≤ visible rows + 2.

## G2 Money correctness (Gate: `make test`, `make mutate`, holdout; Review)

1. `AGENTS.md` money rules unchanged: Rules only, round fees up and prices down, unknown is nil with a reason, 15% when the house is unknown, never project from stale data.
2. **No new money helper outside Rules.** `Rules.Mul`, `Rules.UnitCeil` and `Rules.Share` (author decision 2) go in through spec → `tools/oracle.py` → `shared/Model/Rules.lua` → killed mutants, once, in `shared/`, before any prototype uses them. Prototypes copy `shared/Model/Rules.lua` byte for byte (gate: "rules identical").
3. **Basis has a source.** Purchase (invoice), manual (`/st bought`) or vendor; the row shows which. A flip is never valued at the vendor price.
4. **A bought stack** is not projected from a current price that is not newer than the purchase (author decision 1). Until the author decides, show the row with a "price from before you bought" badge and no profit number.
5. **Resale Picks require live depth.** The entire cheapest tier must fit the purchase limits. The next listing limits the target. Use the 120-second expiry again at handoff. Keep unverified forecasts in Speculative.
6. **Confidence filters and orders; it never changes a number.** Bag listing, money qualification, trust and permission to recommend are four separate decisions. The one trust exclusion, on Sell and Buy alike, is price days in the lookback fewer than the player's "required price days" setting (`minPoints`; equal passes): the row moves to a counted disclosure, inspection only, and gets no Sell next, mark, tooltip recommendation, buy plan or shopping list entry. Provisional, wide spread and a low score are labels only; no fixed `pointsMed` threshold hides a row (2026-12-08, author decision).
7. **Deposits and cuts carry a source** (money drop, client function, estimate); an estimate has a badge and never enters a projection as exact.
8. **Each invoice counts once**, including two identical mails. The idempotency key is in the spec.
9. Holdout: `tests/acceptance/test_holdout.lua` stays unseen by builders. Add new unseen holdout cases after p11–p13 are built, before scoring.

## G3 Gold by source (Gate: unit tests on a recorded event sequence; Review)

Finance groups gold changes by source. The game reports the balance. SellThat uses game events to identify the source.

1. **Realized gold comes from `GetMoney` deltas only.** Record each change once. The daily net across all sources plus any unrecorded change must equal the closing balance minus the opening balance. A property test checks this over random event sequences.
2. **Assign a source only when the game supplies one clear reason.** Use the open window or a recent action such as a quest turn-in. A loot window can close before the purse changes. In that case, require both the gain and `CHAT_MSG_MONEY` within the [delayed loot window](contracts.md#5-player_money-timing-probe-openspecspecsgold-sourcesspecmd). Missing or conflicting evidence leaves the change under **Other (unknown)**.
3. AH sales use the seller mail invoice (G2.8), so they match Report 2. AH purchases use the gold drop at Buy (decision 2026-12-08).
4. Attribution is plain Lua in `Model/`, fed events by the adapter; only subtraction and addition of game-given copper. Its rules go in the spec before release.
5. Verify every event and function used exists on both clients (`tools/clients/*.json` or the probe); list each in `docs/contracts.md`.

## G4 Integrations and game API (Gate: ct tests; Review)

1. Game calls only in `Core/Adapter*.lua`; Auctionator only through `Integrations/Auctionator.lua`, in `pcall`, off for the session on failure.
2. **Every unofficial or unprobed behavior** (list in `docs/prototype-scores.md`, "Before more code") has: a guard, a fallback, a player-visible label when the fallback is in use, and an entry in `docs/contracts.md`.
3. **Mocks prove reach.** Each integration mock lives in one shared fixture (`tests/fixtures/auctionator.lua`) and each ct test that claims a path asserts the path ran (for example, the sweep read more than 0 universe items).
4. Choose code paths by function presence, never by client name. Both clients in every ct run.
5. Protected actions stay with the player: no post, buy or tab click from a timer or event; a hand-off says what to do when it fails.

## G5 UX (Review against `docs/ux-design.md`)

1. Audit the flow, review a working HTML mock and obtain owner approval. Compose the approved design with public LibThatThat controls. File missing capabilities upstream.
2. Use keyed LTT lists or tables, item icons, quality colors, trend sparklines and data age and source on numbers.
3. One report widget, two hosts: the AH tab (actions on) and `/st` (read-only outside the AH).
4. The AH tab is installed after `AUCTION_HOUSE_SHOW`, next frame, first free tab number, and coexists with Auctionator's tabs (test: tab count and order with Auctionator's tabs present).
5. Empty and error states from the design, with its copy, as `L["…"]` sentences.
6. Mask and tooltip colors do not collide with KeepThat (purple, green) or each other's amber; text, not color alone, carries meaning.

## G6 Process and tests (Gate)

1. `make check`, `make test`, `make mutate`, `make test-ct` and `make plan` pass. Use a CheckThat toolkit whose `ctx_api` matches the stamp in `AGENTS.md`.
2. Each prototype adds tests for its money paths, not only UI wiring; unit-check counts are not a score.
3. Update [the foundation plan](../plans/sellthat.foundation.yaml) or [the live probes](../plans/sellthat.probes.yaml) in the same change as any log line or fact the plan checks.
4. `DESIGN-NOTES.md` per prototype: approach, which grafts it took and from where, every guardrail above with how it is met, measured vs assumed, known gaps.

## Trading safeguards reviewed after the Essence of Air playtest

Run `make check-policy` to check both holdouts offline. The same gate runs in `make check` and `make foundation`. It requires LuaJIT, Python 3 and Conftest or OPA. It does not load player data.

- **G2.11** in [the trading policy](../policy/g2_11_trading.rego) evaluates [observations from addon code](../tools/trading_observations.lua). The probe supplies a qualified historical opportunity. It runs the live exit, plan, ledger summary, Finance and foundation isolation paths with controlled inputs. Rego owns the expected values, including the distinction between an unknown cost and missing evidence. The positive control requires a profitable pick to survive. A separate nine-unit case uses a 12,001 copper resale price to check per-unit fee rounding for faction and unknown houses.
- **G6.9** in [the foundation policy](../policy/g6_9_foundation.rego) reads the plan and CI workflow as YAML. It checks both client files, the ten step IDs in order, the required facts and log patterns for each step, approved commands, pinned toolkit, Make targets and mutation timeout. The CI job must run and propagate failures. Review the policy when changing these contracts. CheckThat still validates the compiled plan and exercises the full client event paths.
- **G6.10** [library checks](../policy/g6_10_libraries.rego) require the pinned inventory and an empty presentation violations list. [Source inspection](../tools/library_pins.py) flags direct Ace rendering, child traversal and hand-built interactive controls outside named native exceptions. Reject malformed observations. G1.12 also checks shared list binding for offscreen API use.


| Priority | Failure to prevent | Current evidence | Enforced guardrail |
| --- | --- | --- | --- |
| 1 | A high historical price hides a loss at the next listing | `test_quickscan.lua` replays nine units at 87s 22c with 40 at 89s 25c. Both clients reject the trade, partial clearance and expired quotes. | Conflicting browse totals invalidate the pick. Find compares the next matching stack reply with the plan and warns on a mismatch. Players confirm the final stack in Auctionator. |
| 1 | A plan looks profitable because losses disappeared | `test_trade_history.lua` links a purchase across reload, cancellation, expiry and sale. `test_trades.lua` checks incomplete and mixed lots. | Finance reports unmatched units, free stock missing from bags, unknown basis and unexplained lot reductions. Reserved units stay out of the bag check. |
| 1 | A test run changes the player's inventory, money or preferences | `test_foundation.lua` checks live search wiring, purse, pins, purchases and settings. `tools/check_foundation.py` checks the imported command list and required automatic assertions. | The named run blocks the trading button and automatic list export. It excludes test time, picks and live search replies from trading history. The CLI checks the title, action type, commands and step IDs. |
| 2 | A strategy gets credit for an independent purchase | Original Find and export data survive later scans. The fallback can match the same item and character for seven days. | Finance counts Find, explicit list, automatic export, manual and uncertain matches separately. A later export cannot change the action recorded at the click. |
| 2 | Unobserved or self-listed items inflate apparent opportunities | Follow-ups use timed direct replies and skip missed windows. A target hit is an asking price. | Exclude partial results and detected own auctions. Count verified checks over due picks at each horizon. Earlier unverified checks do not count. |
| 2 | One quick sale dominates hourly earnings or win rate | Finance displays active time, units, completed sample sizes and holding time. AFK flags and gaps over two minutes break a session. | Warn below three completed purchases or 15 active minutes. Collection includes mail delay. These rates do not change rankings. |
| 3 | A green plan replay hides a broken integration | Replay supplies synthetic evidence. Fake-client tests check actual emitted facts and UI behavior. | CI smoke-tests the staged addon on both clients with CheckThat pinned by commit. Local final verification runs the full foundation gate. A mutation that exceeds ten seconds fails the gate. |

### Foundation procedure

During development, use `make test-fast FOCUS=layout` or a matching client case. Run `make ci` for the compact addon checks. The workflow adds Rust for companion input changes. Before a release tag, `make verify-release` covers both clients, policies, mutation and Rust. Manual CI runs the same suites. Use `make integration` for simulator, performance and plan checks alone. For the foundation gate, run `make foundation` with CheckThat on the path. It runs unit, acceptance, packaging, policy, functional, performance and plan checks on the build. Run `make mutate` separately when the calculator changes. The compiled plan is `build/sellthat.ct`. Import it in CheckThat and start near an auctioneer with the auction house closed, Auctionator loaded and the SellThat tab enabled.

All ten steps use required assertions. Open the auction house when prompted for the tab check. Keep it open for Quick Scan. The price sweep can finish in the background while you check the tab. If it stays pending, check Auctionator and reopen the auction house before the search. When prompted, press Run or use the CT macro for the one-item search, reload and audit. Wait for each result before pressing again. The CT macro can follow the current step in CheckThat settings. A timed-out search with zero replies fails. A real empty reply passes. After the run, reload or log out to save the evidence. Use `ct collect --plan plans/sellthat.foundation.yaml` with the game folder configured to review a live run.

**Optional visual check outside the foundation plan.** At your usual UI scale, open SellThat and scroll Finance. Check that the header, amounts and strategy columns remain readable without clipping.

### Live probes for old issue 4 and old issue 5

Run the foundation plan first and save it with `/reload`. Use `/ct import` to load `build/sellthat.probes.ct` on the same character. Start **SellThat live probes** with **Build and settings** selected. Choose the other categories you can test. The probes use your normal settings.

**While you play.** Check the SellThat settings window, then close it. Leave CheckThat on the Settings card. Keep the card visible on builds without hidden-card updates. The six background checks below can finish in any order.

**Check your progress.** Type `/ct tracker` and expand a category, or type `/ct categories` to see the results in chat. Finishing the last card can leave background checks pending. Press Pass on the Settings card when you are ready to continue. Never repeat a paid action just to complete a check.

| Pending observation | What to do during normal play |
| --- | --- |
| Auctionator | Open the auction house. If the update stays pending, run a full scan. |
| Vendor sale or purchase | Sell an unwanted item or buy an item you need. Either can come first. |
| Repair | Pay for a repair with your own gold when equipment is damaged. |
| Quest | Close other windows and turn in a quest with a coin reward. |
| Loot | Take coins from a defeated enemy. |

The plan looks for each exact `money.source` line written since run start. This preserves earlier changes when multiple sources arrive before one check. A generic gain or loss cannot complete these steps. If a source stays pending after an action, save the run for review. A late or ambiguous change can be classified as Other. For delayed loot, check for both `CHAT_MSG_MONEY` and a purse gain within 250 ms after the first `LOOT_CLOSED`. A Loot pass with the window still open does not validate this order.

Clear **Forever multisell** at the start for a timing-only run. Any paid seller invoice works. Keep **Seller payment** enabled for a multisell run. On Forever, bring two identical non-commodity items you intend to sell. Use one multisell at a distinct buyout without other open auctions of that item. Note the displayed price for one item. Wait on the invoice selection card for the first paid sale. Collect once. The optional comparison reads the recorded payment. Skip the comparison if you skipped the post or collected a different sale. A skip leaves that check open. Retry timed cards after travel. Avoid other gold changes during a measurement.

Run `make plan` to compile both imports. The shared `plans/sellthat.hooks.lua` fixture supplies Auctionator in replay and tests early, stale, unrelated and out-of-order evidence on both clients. Pass `--hooks plans/sellthat.hooks.lua` when using `ct replay-flow` directly.

After each run use `/reload` or log out. Collect promptly while the timestamped events remain in SellThat’s 200-line debug log. A `/ct export` can show a classification pass without the timestamps needed to measure delay. With `CT_WOW` set, collect locally and review with ct-verify.

```sh
ct collect --plan plans/sellthat.probes.yaml --dest evidence
ct status --dest evidence
ct report --dest evidence --addon-src SellThat --plan plans/sellthat.probes.yaml
```

Check each run against its own plan digest and addon version. See [the timing table](contracts.md#5-player_money-timing-probe-openspecspecsgold-sourcesspecmd) for the values to record. Keep raw evidence out of Git.

## From p11–p13 (2026-12-08)

| What happened | Guardrail |
| --- | --- |
| All three passed every gate, yet Codex found layout defects in each (p12 name over quantity by 34 units, detail panes that did not scroll, the bar over the tabs). No gate checked geometry. | **G5.7** Geometry is a gate: column adjacency, scroll extent and row frames ≤ visible + 2 at the Era, Forever and `/st` host rectangles of `docs/ux-layout.md`. Layout numbers live in a pure `Model/Layout.lua` so a shared test can read them. |
| The first Codex pass gave principles; builders guessed geometry three different ways. | **G5.8** A UX hand-off includes a layout sheet with numbers (`docs/ux-layout.md`) before building, not after. |
| Gold-by-source timing differed in all three (p12 10 s and 1 s; p11 2 s and 5 s; p13 5 s, same-clock quest, closed-in-frame windows), and p11 and p13 had no gap handling, so their "sum identity" test proved a weaker claim. | **G3.6** A new money capability is specced (OpenSpec) before the build, not before release. **G3.7** One shared property test and event fixture for gold attribution, not one per prototype. |
| Each builder cut price history to 15 days on its own to pass the size gate, which silently shortened trends. | **G1.10** Retention is an author decision. Builders meet a size limit by trimming to a budget, never by shortening the protected trend window (decision 2026-12-08: 90 days, trimmed by size). |
| The fake client cannot lay out ScrollBox, so every prototype runs only the fallback in tests. | **G6.6** A code path no test can run is listed as "unmeasured" in DESIGN-NOTES and gets an in-game step in `plans/acceptance.yaml`. |
| The acceptance plan had to make the probes player-judged, because no prototype logs the values (invoice tuple, duration codes, house type, money-event timing). | **G4.6** Log each probe value once, as a CheckThat fact or debug line, so a plan can check it automatically. |
| Addon size grew from 2.6k to 4.4–5.2k lines after the layout fixes. | **G6.7** Report lines per feature in DESIGN-NOTES. Growth without a new feature is reviewed. |
| Builder reports matched my own gate runs every time. | Keep independent re-runs anyway (G6.1). They are cheap and caught nothing only because the gates were strict. |

## From v0.16.0 review (2026-12-11)

Every guardrail added from the v0.16.0 codebase and companion review is enforced by an Open Policy Agent (OPA) Rego policy in `policy/` evaluated against `tools/inspect_guardrails.py` (`make check-policy`), alongside unit and fake-client tests.

| What happened | Guardrail |
| --- | --- |
| `G1.9` gated list row pooling and `G1.6` gated chart redraws on data change, yet `UI/Settings.lua` orphaned ~70 C++ frames/textures via `SetParent(nil)` on every click, `Chart:Resize` cleared `self.sig` even when `(w, h)` did not change, and `DrawOverview` ran full Finance ledger sorts (`FinData`) during Sell/Buy redraws. | **G1.11** Dynamic UI panels, settings pages, and overlays pool and reuse every frame and region (`0` `:SetParent(nil)` calls and `0` unpooled `CreateFrame`/`CreateTexture`/`CreateFontString` calls inside `Redraw`/`Refresh`). `Chart:Resize` returns early when `(w, h)` is unchanged, and shared overview cards never invoke `FinData`. Gate: `policy/g1_11_ui_pooling.rego`. |
| `G1.1` tested `Sweep()`, so two later paths reintroduced scan-scale `GetItemInfo` / `RequestLoadItemDataByID` storms: `Core.FlipRows` pre-qualification and typing into the Buy search box in `UI/Report.lua`. | **G1.12** Off-screen filtering, sorting, search, and pre-qualification never call server-loading item APIs (`Adapter.ItemInfo` / `Adapter.ItemDetails`). Pre-qualify with static `VendorData.SellPrice`, filter names with `CachedItemName`, and debounce search input (`0 < delay <= 0.5 s`). Gate: `policy/g1_12_offscreen_item_api.rego`. |
| `tools/score.py` only scanned `prototypes/`, missed float threshold multipliers (`* 0.70`, `0.85`), basis-point divisions (`bp / 100`, `spent / budget`), and a second AH fee calculator in `Model/Reset.lua`. | **G2.10** No file in `SellThat/` except `Model/Rules.lua` multiplies or divides copper, basis points, budgets, or price-zone ratios (including float multipliers), and `SellThat/Model/Rules.lua` stays byte-identical to `shared/Model/Rules.lua`. Every financial strategy module delegates arithmetic to `Rules.lua` with oracle vectors and killed mutants. Gate: `policy/g2_10_money_only_in_rules.rego`, `tools/check-money.sh`, `tests/acceptance/test_contract.lua`. |
| On Forever (`16001`), `C_AuctionHouse.PostItem` posts `quantity` separate 1-unit auctions at per-unit prices and `GetOwnedAuctions` returns per-unit `buyoutAmount` for commodities (`quantity > 1`). Sharing stack-price logic with Classic Era `StartAuction` mis-booked deposits, buyouts, and Smart Cancel thresholds by `quantity`×. | **G4.7** Never share unit-vs-stack price or quantity semantics across `StartAuction`, `C_AuctionHouse.PostItem`, `C_AuctionHouse.PostCommodity`, and `GetOwnedAuctions`. Normalize each API at `Core/Adapter_AH.lua` and `Core/Core.lua` by capability presence (never client name), with paired Era and Forever multi-quantity tests. Gate: `policy/g4_7_ah_semantics.rego`. |
| `tests/test_locale.lua` checked `%d`/`%s` token order, missing an unescaped `85%` inside a formatted string (crashing `string.format` across all 6 locales) and missing `L[...] ..` UI string concatenations. | **G5.10** Every localized format string executes cleanly under `string.format` across all 6 locales (`enUS`, `deDE`, `frFR`, `esES`, `ruRU`, `zhCN`) with 100% key parity and no raw `|`, and `SellThat/UI/` never concatenates `L[...]` fragments (`..`). Gate: `policy/g5_10_locale_integrity.rego`, `tests/test_locale.lua`. |
| CI only ran `make test`, `make check`, and `make mutate`, allowing `Model/Layout.lua` regions, TOC versions, `CHANGELOG.md`, `docs/ux-layout.md`, `plans/sellthat.foundation.yaml`, and `tests/ct` version expectations to drift apart across `0.3.1` → `0.16.0`. | **G6.8** Keep both TOC versions, TOC file lists, `CHANGELOG.md`, `Model/Layout.lua` regions in `docs/ux-layout.md`, and `plans/sellthat.foundation.yaml` version floors synchronized on every change, and surface CheckThat-gated version drift before release. Gate: `policy/g6_8_repo_sync.rego`, `tools/check-version.sh`. |

## G7 Companion app and generated data (Gate: `make check-policy`, `make check-companion`)

1. **G7.1 Untrusted external and SavedVariables data.** Run data source plugins in the Luau sandbox with the limits of `companion/plugins/spec/v1`. Only `companion/src/web.rs` goes online: one connection, at least 1 second between requests, a stop after 429 or 503 and at least 15 minutes between syncs. Only `schedule.rs` (the refresh job) and `gui/source.rs` (open the plugins folder) start other programs. Cap HTTP response bodies (`<= 64 MiB`), clamp `utc_day` windows and calendar spans (`<= 366` days), clamp copper strictly to `[1, 2^53 - 1]`, cap SavedVariables Lua parser recursion depth (`<= 64`), validate attribution URLs (`https://`), escape control bytes (`\000`–`\031`, `\127`) and WoW `||` pipes in generated Lua, and neutralize spreadsheet formula prefixes (`=`, `+`, `-`, `@`, `\t`, `\r`) in CSV/TSV text cells. Gate: `policy/g7_1_companion_untrusted.rego`, `cargo test --locked`.
2. **G7.2 Atomic, monotonic data delivery.** Generated outside-price files live only in `SellThat_Data/` (never inside `SellThat/`), guard `_G.SellThat_OutsideData` by `generatedAt` monotonicity, share multi-market primary tables via `local primary_items`, and write every output via a PID-unique sibling temp file + `sync_all()` + atomic rename. Gate: `policy/g7_2_companion_delivery.rego`.
3. **G7.3 Static data generators verify domain invariants.** `tools/vendor_inputs.json` and `tools/gen_vendor_data.py` enforce positive integer copper `< 2^53`, unique sorted item IDs, `sell < npcBuy` for every item present in both tables, byte-identical `SellThat/Data/VendorData.lua` output (`--check`), and source attribution in `THIRD_PARTY.md`. Gate: `policy/g7_3_static_data.rego`, `python3 tools/gen_vendor_data.py --check`.
4. **G7.4 Companion zero-warning CI and local gate.** `companion/` locks dependencies (`Cargo.lock`), compiles with zero warnings (`-D warnings`), and runs both `cargo test --locked` and the Rego policy suite in `Makefile` and `.github/workflows/ci.yml`. Gate: `policy/g7_4_companion_ci.rego`.

## Author decisions (2026-12-08)

- Test p12 first, in game. Version 0.1.0. Commit approved.
- Price history: 90 days, trimmed by size.
- No KeepThat dependency. SellThat stays standalone. Only the mask colors stay clear of KeepThat's.
- Data has gaps (offline, addon off, another PC). Finance shows an "Unrecorded change" line so the sources still sum exactly. **Every chart breaks at a gap and marks it; no line or bar joins across missing days** (G5.9).
- AH purchases are recorded from the gold drop at Buy (final); the buyer invoice only confirms it. AH sales still come from the seller invoice. This replaces G3.3 for purchases.

## Author decisions (2026-12-07)

- Split by architecture: **p11** graft-merge on today's `SellThat/` (Ace; grafts p04 sell bar, p06 confidence, p07 settings and KeepThat coexistence, p09 AH tab, p03 gold chart); **p12** finance-first (p03 ledger, p08-style money events for gold by source, plus the p05 loop); **p13** lean AH-native (p10 no-Ace core, p09 tab, p04 queue, p06 confidence).
- Decision 1: a current price not newer than the purchase is ignored; the trend alone values a bought stack, with a badge.
- Decision 2: add `Rules.Mul`, `Rules.UnitCeil`, `Rules.Share` first (G2.2).
- Decision 4: flip quantity stays the `flipQty` setting; each flip row says "quantity assumed".

## Entry points the shared gates use

`tests/perf` and `tests/size` drive every prototype through: `ns.Core.Today`, `Observe`, `Sweep`, `Refresh`, `OnScanDone`, `sweeping`, `flips`; `ns.Adapter.ItemInfo`, `After`, `BagStacks`; `ns.Integrations.Start`; `ns.plan.picks`; `ns.db.scanSet`, `ns.db.prices` (written only through `Observe`), `ns.db.settings`; `/st set`; the `SellThatDB` saved variable. Keep these names and meanings.

## Before p11–p13 code

1. Codex design in `docs/ux-design.md` (requested 2026-12-07).
2. Done: `tests/perf` covers the scan, scan-done coalescing, item-info events, a bag change and settings changes on `tests/fixtures/auctionator.lua`; `tests/size` gates G1.7. Each prototype adds the AH-tab open-and-scroll part of G1.9 for its own UI.
3. Rules helpers (G2.2), if the author approves decision 2; otherwise prototypes keep the existing `Flips.lua` helpers unchanged.

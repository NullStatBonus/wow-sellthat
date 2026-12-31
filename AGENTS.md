# SellThat

SellThat finds the items in your bags, and in Auctionator's full-scan results, that sell for a high profit after auction house fees, and tracks what you projected against what you earned. It complements Auctionator; it never replaces its scanning or posting. It follows the conventions of KeepThat (`../wow-keepthat`): when this file is silent, do what KeepThat's `AGENTS.md` says, with `SellThat`, `/st` and `st.s<N>.<M>` in place of `KeepThat`, `/kt` and `kt.s<N>.<M>`.

## Money rules (read first)

- **Rules first.** `openspec/specs/profit-rules/spec.md` defines every fee, trend, profit, margin and ledger number. Change the spec first, then `tools/oracle.py` (the independent second implementation), then `Model/Rules.lua`, in that order and in one change.
- **One calculator.** Only `SellThat/Model/Rules.lua` computes fees, trends, profit and margins. Any other file that multiplies or divides money is a defect. `tools/check-rules.sh` fails when a copy of `Rules.lua` differs from `shared/Model/Rules.lua`.
- **Never overstate a projection.** Round fees up and prices down. Treat an unknown house as neutral (15%). Never project from a stale or unknown price. Unknown is `nil` with a reason, never 0.
- **Realized numbers come from the game.** Use the mail invoice and money changes as they are. Count each invoice once.
- **Gates.** `make test` runs `tests/test_rules.lua` (10,000+ oracle vectors). `make mutate` runs `tools/mutate_rules.py`: every mutant of `Rules.lua` must fail the tests. A change to `Rules.lua` without a killed mutant for the new rule is incomplete.

## UX

Audit addon-owned UX before integration. Map each flow and failure state to a public LibThatThat API, then use an interactive HTML mock with representative data and owner approval before changing visuals. Follow the [integration guide](docs/design-integration.md) and LTT #50.

Preserve recognizable profit and loss cues, readable report navigation and the selected item. Keep the sign with the amount. Check narrow and wide reports, a pending settings draft and a canceled merchant decision. Only the host can authorize a transaction.

Keep Home first, then feature pages, optional Advanced, Profiles and About. Use the shared Profiles page. Match the active profile label to its header without changing stored keys. Group distinct tasks with quiet ruled headings. Fit controls to labels, place related actions left to right and wrap when needed. Keep icon actions unboxed unless explicitly requested. Test the affected flows at narrow and wide sizes on Era and Forever. Start with `tests/ct/test_finance.lua`, `tests/ct/test_geometry.lua` and `tests/ct/test_settings_draft.lua`.

Maintainers with a local `wow-addon-ux` checkout can consult **Other addons, Settings and Power tools** in `guide/index.html` and run `python3 "${WOW_ADDON_UX:-$HOME/projects/wow-addon-ux}/check.py" SellThat` from this repository for Settings changes. This is optional. Keep all required guidance and tests here. Never require that checkout for builds, CI or review. Capture cross-addon decisions there when available and carry each approved rule into the affected host tests.

## Clients

Two TOC files, the same as KeepThat: `SellThat_Vanilla.toc` (Classic Era, interface 11509) and `SellThat_Camelot.toc` (WoW Forever, interface 16001). The clients differ in the auction house API, measured in CheckThat's client files (`tools/clients/*.json`):

| | Classic Era 11509 | WoW Forever 16001 |
| --- | --- | --- |
| Auction house | legacy: `PostAuction`, `StartAuction`, `CalculateAuctionDeposit`, `GetAuctionDeposit`, `GetOwnerAuctionItems`, `QueryAuctionItems` | `C_AuctionHouse`: `PostItem`, `PostCommodity`, `CalculateItemDeposit`, `CalculateCommodityDeposit`, `GetOwnedAuctions` (no legacy functions) |
| Mail invoices | `GetInboxInvoiceInfo`, `TakeInboxMoney` | the same |
| Money | `GetMoney` | the same |

Choose the code path by checking whether the function exists, never by the client's name.

## Auctionator

Auctionator's public API is `Auctionator.API.v1` (KeepThat `docs/contracts.md`, "Auctionator"): `GetAuctionPriceByItemID`, `GetAuctionAgeByItemID` (days; nil past 21), `GetVendorPriceByItemID`, `CreateShoppingList`, `ConvertToSearchString`, and, to be confirmed by a probe, `RegisterForDBUpdate`. Every call is in `pcall` with `callerID = "SellThat"`. Anything not in `API.v1` (its `Database`, its frames) is unofficial: read it only in `Integrations/Auctionator.lua`, guarded, with a fallback, and record what it provided in `docs/contracts.md`.

## CheckThat

CheckThat integration: doc 12, api 5, plan 6, offline 11, ctx 11

- To update the integration, start at https://raw.githubusercontent.com/NullStatBonus/wow-checkthat/main/docs/agent-integration.md. Follow the contract from the same release tag or review commit as the toolkit.
- Pin CheckThat by full commit SHA in `ci.yml` and `release.yml`. Any commit merged to its `main` counts as a stable release for offline tests. Do not wait for a tag.
- Tests run at offline level 11. Run `ct setup --ui-source` once per computer.
- Before any change to the CheckThat integration file, a plan or a ct test, fetch that file and compare its ct-integration block with the stamp above. If any number there is higher, follow its Procedure first.
- All CheckThat calls live in `SellThat/Integrations/CheckThat.lua` and are guarded; the addon works without CheckThat.
- `plans/sellthat.foundation.yaml` is the plan of record. Update it in the same change as any log line, fact or entry it checks. Never rename a step id.
- Before handing a plan to a tester, run the Verify commands of that file on each plan.

## Completion summary

- Start the final message of a finished change, review or investigation with a summary of at most five sentences, in ASD-STE100 Simplified Technical English.
- Give the result, how you verified it, the main risk, what stays open and what the author must decide. Skip what does not apply.
- Put any full report or draft after the summary, uncut.

## Jev judgments

- When the evidence leaves a cause unclear (plan or addon fault, addon or fake client drift), ask a Jev tool if one is available, at any point in the work.
- Report the answer with its probability. Below 0.8, the cause is unknown: look for more evidence or say so. For a "no", use 1 minus the "yes" probability.
- Tests, log lines and `ct.py` results outrank Jev.
- Send only the excerpt the question needs, without character names. Never send API keys, whole saved variables files or evidence folders.
- Never call Jev from an addon's code, tests, tools or build scripts. Their results stay deterministic.

## Testing policy

- For UI changes, check the affected flow on simulated Era and Forever with CheckThat `--confidence`.
- Keep owner approval for new visual designs. Save live-only checks for the playtest. Follow Testing by development stage.
- Select a unit test with `luajit tests/run.lua <name>` or a client flow with `ct test SellThat --tests tests/ct --name <text> --client both --confidence`.
- Cover each new behavior with a focused test. Confirm it fails for the intended reason before the fix and passes after it. If the code already exists, temporarily break the behavior to confirm the test catches it.
- Once behavior and output formats settle, run the affected callers together and each affected end-to-end workflow once. Reuse passing results until a relevant input changes or a failure needs investigation.
- For client comparisons, select the UI sources explicitly and confirm which providers loaded on Era and Forever. Check exit codes and fresh outputs. Keep timed benchmarks separate from competing workloads.
- **One file, one behavior.** Name a test file for the behavior it owns. `ct test` runs files in parallel, so a large or slow file sets the total time. `make check` warns above 600 lines.
- **Prove a safety check.** A new check that stops a sale, a cancel or a post needs a test in `tests/ct/test_sale_guards.lua` or `tests/ct/test_auction_guards.lua` that fails when the check is removed.
- **Keep output short.** Use quiet flags or enable `pipefail` before piping through `tail` so a failed test stays visible.
- **Circuit breaker.** If a test still fails after two fix attempts, stop. Summarize the most likely root cause and ask the author before editing further.
- Before merging, require green CI and completed local verification including the mutation gate and Rust checks. Keep the release and direct-push safeguards.

## Conventions

- **Game calls live in `Core/Adapter*.lua` only** (`Core/Adapter.lua` plus one `Core/Adapter_<Area>.lua` per feature area, each adding functions to `ns.Adapter`). Every function the game provides is read there, guarded and in `pcall`, returning nil when missing; feature modules never call `C_*`, container, unit, item or tooltip functions directly. Unknown data is nil, never 0 or false.
- **Logic is plain Lua.** `Model/` and `Data/` have no game globals, so they run under `luajit tests/run.lua`. UI and integration modules take the adapter as input so tests can pass a fake.
- **Integrations are optional and contained.** Each one lives in its own file under `Integrations/`, detects its addon, runs inside `pcall`, and on any failure turns itself off for the session and records why in the debug report. A missing or changed addon never raises a Lua error.
- **Every player-facing sentence is `L["The whole English sentence"]`.** No concatenation, no variable keys. `tests/test_locale.lua` enforces this. See `docs/localization.md`.
- **New files go in both TOC files in the same order** (`make check` fails otherwise). The `Locales` files load first; `Libs/` is loaded by `embeds.xml`.
- **Generated data is never edited by hand.** Files in `Data/` come from `tools/`; change the inputs or the generator and regenerate. Credit every data source in `THIRD_PARTY.md`.
- **Chat text** never contains a raw `|`; double it.
- Choose game API code paths by checking whether the function exists, never by the client's name.
- Persistent visuals default to the LibThatThat default colors (LTT Classic), with LTT themes and a user-selectable color. Paint SellThat's own text and fills from `ns.Theme.COLORS`, never with a fixed color. Draw no fill, border, or texture at zero opacity. Keep text and icons dimmable and avoid bright fixed-position fills.
- Compose addon-owned screens, controls and recovery with LibThatThat. Request a shared capability upstream when missing. Keep gameplay commands and documented native game anchors in SellThat. Do not render Ace widgets, patch shared children or add parallel fallbacks.

## OpenSpec, Git, and releases

- Track new work in GitHub issues. Find or create the issue before implementation. Link the PR to the issue and include verification results.

- Follow the matching workflow under `.claude/skills/`. The archive procedure is in `.claude/skills/openspec-archive-change/SKILL.md` (`/opsx:archive` in Claude Code).
- Bump the version once per OpenSpec change when its specs are applied to `openspec/specs/` during sync or archive. If `/opsx:sync` already set the version, keep it at archive.
- Set the same `## Version:` in `SellThat/SellThat_Vanilla.toc` and `SellThat/SellThat_Camelot.toc`. These are the only files that hard-code the addon version.
- Before 1.0, bump minor for a new capability or player-visible feature and patch for a fix or modification to existing behavior. From 1.0 onward, follow semantic versioning. Breaking saved settings or data requires a major bump from 1.0 onward.
- Archive before committing, pushing, or opening a PR for the change. Keep the code, synced specs, archive, version bump, and matching `## X.Y.Z` changelog section in the same commit. Name the new version in the commit message. A change still active in `openspec/changes/` is ineligible for commit.
- Write `CHANGELOG.md` at archive. Order entries by `New:`, `Changed:`, `Fixed:`, and `Removed:`. Bold the main item. For each fix, say what players saw before. Write one short line per entry in ASD-STE100 Simplified Technical English. Use active voice, simple tenses, common words, one fact per sentence, and at most 20 words per sentence. Describe what players see. Put settings-page, debug-report, and implementation details in the `docs/` guides.
- To publish, tag the archive commit `vX.Y.Z`, matching the TOC version, and push the tag as described in `docs/publishing.md`.

## Layout

`SellThat/` is the addon (promoted from prototype p12, finance-first). `shared/Model/Rules.lua` is the master copy of the calculator. The explored prototypes are not in this repository. `tests/acceptance/` holds the scoring contract and the holdout checks; `make test` runs unit tests, `make test-ct` the fake-client tests, `make check` the packaging and Rules-copy checks, `make plan` the CheckThat plan checks.

## Testing by development stage

- **During development, run FOCUSED tests only.** Use `make test-fast FOCUS=...` or the smallest relevant test command. Exercise affected player flows on both simulated clients. Do not run exhaustive suites on intermediate edits, saves, pushes or playtest installs.
- When the code is complete, use CT Visual in a browser to test the affected trading controls with simulated data on Era and Forever.
  Verify the changed state, clipping, overlap and expected interaction. HIGH confidence never waives this.
  Fix defects and recheck affected cases. Missing, failed or incomplete browser checks block playtesting.
- After direct and visual checks pass, prepare the final build for an authorized install on both clients. Preserve SellThat_Data and saved variables.
- After owner playtest approval, open the PR. Account for the full suite once per piece of work.
  PR CI owns `make ci`, packaging and `make test-ct` (regular and performance, Era and Forever).
  While CI is pending, rejoin it. Never mirror its full runs on any host.
  Before a broad run, name the missing gate or explicit request and check for a prior
  result or active job with the same inputs and pin. Keep benchmarks to named cases.
- Run the remaining required gates on linux-build. Record `make plan`, `make mutate` and
  `make check-companion` individually. Keep local mutation and Rust checks. Record any
  permitted reuse with the passing result, tested revision and unchanged relevant inputs.
  Reserve `make test-size` and `make test-size90` for release or a specific size requirement.
- Use `make test-full` only for a required standalone full run without equivalent CI coverage
  or on explicit request. Record the tested commit and every required result in the PR.
  Do not repeat the full suite for pushes, merges or fixes. A CI failure calls for the
  smallest failing case or file, an affected recheck, then CI. A timeout calls for profiling
  that file under the original limit. Preserve assertions, levels and timeouts unless approved.
  Match a distinctive test name, verify the selected cases and save each exit before filtering.
  Get fresh playtest approval for player-facing fixes.
  When the full result and required CI are green, ask for separate merge approval.
- For work with no playable changes, keep the applicable checks and approvals. Skip the game install and playtest.
- Before a release tag, require a passing `make verify-release` record for the exact clean commit.
  Reuse a valid record. Join an active run. Otherwise run it once. A missing or failed result blocks the tag.
  A playtest, PR or merge alone never requires release verification.

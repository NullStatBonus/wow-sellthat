# SellThat plan verification

## CheckThat main at bf786a2c

CI and releases pin CheckThat to `bf786a2c`, a commit on its `main` after 1.9.0. A test that crashes its process now fails. Any commit merged there counts as a stable release for offline tests. Tests run at offline level 11 with Blizzard's own UI code. Run `ct setup --ui-source` once per computer.

The Makefile sets `CT_FORK=0`, so each test loads the addon again. 1.9.0 shares loads by default, and `bf786a2c` does not. For the Junk, Safety and Sale guard files on Forever, one run of 1.9.0 with sharing took 695 seconds of CPU time and one without it took 444. The Makefile also sets `CT_TEST_TIMEOUT=900`: at level 11 the same three files run longer than the default 300 seconds on Forever in CI.

Two tests stay at `level = 9`: the scroll extent test in `tests/ct/test_geometry.lua` and the finished flips test in `tests/ct/test_report_parts.lua`. From level 10, 1.9.0 also counts text and nested scroll contents in a scroll range, and no client has confirmed that yet ([wow-checkthat#1266](https://github.com/NullStatBonus/wow-checkthat/issues/1266)).

With the commands below, `ct check-plan` on 1.9.0 replays both plans, but gives PARTIAL confidence and qualifies no control. Review both plans again before you hand one to a tester. At `42bb0b6a` it accepted the foundation plan (`53f22d61`) and the probe plan (`ed657201`) at HIGH confidence on both clients. The two tests declare `clientState` with `UserAddonsDisabled = false` (`H.CLIENT`): Blizzard's addon menu asks this rule at login, and an addon that runs proves the answer. 10 foundation cards and 13 probe cards still need a live run.

The scenario files declare each name that a client can lack under `expectedAbsent`. `H.loginFallbacks` and `H.auctionFallbacks` in `tests/ct/helpers.lua` check what SellThat does without it. When the addon probes a new name, add it there with a check. `tests/ct/companion_sample.lua` shows CheckThat which global the optional SellThat_Data addon sets.

The contract also asks for a test with an older CheckThat and a test with an older saved variables file. `tests/ct/test_hooks.lua` and `tests/ct/test_upgrade.lua` hold them. `tests/ct/test_foundation_guard.lua` holds the foundation tests outside the plan's scenario.

## SellThat 0.35.1 layout review

CheckThat 1.6.0 at CI revision `6fe06ae5` checked the approved LTT layout build (runtime SHA-256 prefix `4b1cc705`). The three plans keep their existing IDs, dependencies and actions. Only their version floor changed. The compiled imports matched the copies used for review.

| Plan | Digest | Era observations | Forever observations | Control awaiting qualification |
|---|---|---|---|---|
| Foundation | `b7b52daf` | 10 of 10 | 10 of 10 | `audit-fact` |
| Live probes | `3cad724f` | 9 of 11 | 11 of 13 | `sale-observation` |
| Windows | `f659e03e` | 6 of 6 | 6 of 6 | `wrong-preview` |

The synthetic Chromium review passed all 20 rendered checks. Each plan still reports `ready: false` on both clients because its baseline is conditional. Keep the stamp unchanged and withhold the imports from testers. Repeat verification with the packaged runtime. Check the live auction tab, server response, seller invoice, native layout and focus separately.

## SellThat 0.35.0

CheckThat `6fe06ae5` replayed the version-only plan edits on both Era and Forever. Step IDs and plan actions are unchanged. `make plan` passed. The foundation (`48412daa`), probes (`a389724a`) and visual (`d401e03c`) reviews passed flow replay. The local browser rendered all 12 cards successfully.

All three `check-plan` runs still report `ready: false`. The conditional baselines prevent qualification of `audit-fact`, `sale-observation` and `wrong-preview`. Keep the three imports out of tester handoff. Verify the live auction host and query, a real receipt and the foreground preview independently. See [minor 17 checks](library-verification.md#libthatthat-17).

## SellThat 0.34.0

CheckThat `6fe06ae5` replayed the updated imports on Era and Forever.
The compiled foundation (`d8b42da5`) and probe (`0a6a7245`) files matched
the imports from `make plan` byte for byte. Browser plan `b1a5e03a` passed
all 12 cards and 20 browser checks with both library versions. The input
fingerprint changed from `e5b9a5e0bb4d4a1a8ce259a05ef9abdcc21ce3898b22b5eb4d6fd90681570584`
on minor 15 to `7f213a3d6d8ea2c9abba2501e3b1fc98e2ef00cf2196bf1eba45cea45c22b3cc`
on minor 16.

All three reviews returned `ready: false` on both clients. The conditional
baselines still prevent CheckThat from qualifying `audit-fact`,
`sale-observation` and `wrong-preview`. Keep all three imports out of
tester handoff. Native testing of LibThatThat minor 16 remains open.

## Earlier playtest and review procedure

The owner completed the old issue 73 playtest on 2026-12-19. CheckThat 1.6.0 replayed both original SellThat 0.33.1 imports on both clients. Both reviews still returned `ready: false`. The baseline scenarios were conditional, so the verifier could not qualify the `audit-fact` and `sale-observation` controls. Keep both imports out of tester handoff until the reviews pass. The [browser review](#browser-review) uses its own optional plan.

Run from the repository root. Use `ct doctor --tools` to check the toolkit and
both local Blizzard UI source paths. The latest review used the CheckThat
1.6.0 checkout, integration doc 11, API 5, offline level 9 and ctx 9.
The foundation and probe plans retain format 1 and require plan revision 5. They use the shared
scenario and event APIs and need no browser renderer.

```sh
ct test SellThat --tests tests/ct --name foundation \
  --require-scenarios tests/ct/scenarios.json --confidence
```

`ct check-plan` in this toolkit looks for tests inside the addon and has no
`--tests` option. Stage a clean copy to keep the fixtures out of the package.
The relative paths matter for the TOCs, replay hooks and Auctionator fixture.

```sh
(
  set -eu
  stage=$(mktemp -d)
  echo "$stage/build/review.json"
  cp -R SellThat plans "$stage/"
  mkdir -p "$stage/SellThat/tests" "$stage/SellThat/fixtures" "$stage/build"
  cp tests/ct/test_foundation.lua tests/ct/helpers.lua tests/ct/companion_sample.lua \
    tests/ct/scenarios.json tests/ct/faults.json "$stage/SellThat/tests/"
  cp tests/fixtures/auctionator.lua "$stage/SellThat/fixtures/"
  cd "$stage"
  ct check-plan SellThat plans/sellthat.foundation.yaml \
    --hooks plans/sellthat.hooks.lua --ui-source --retry st.f4.3 \
    --out build/review.json
)
```

The retry option also checks the audit route. The verifier still checks the full
plan. Each run uses a new directory so an old compiled import cannot affect it.

## Review for old issue 73

**Unverified for handoff.** For SellThat 0.33.1 and plan digest `d8aa2da5`,
six tests and both required scenarios passed. Replay passed and the observer matched all ten
cards on both Classic Era 1.15.9.71313 and WoW Forever 1.60.1.71542. The full
route has four player actions, one reload and no moves, window reopens or
character changes. The audit retry takes two actions over three cards
(`st.f1.1`, `st.f4.2`, `st.f4.3`).

The source scan partially matches four dynamic strings. The scenario
checks the installed hooks (`st.f1.4`), tab registration and conflict count
(`st.f2.2`), the timestamped quick scan result (`st.f3.2`), and purse day and event counts before reload (`st.f4.2`). It also
compares the purse record after reload.

Both clients report `PARTIAL` confidence. SellThat checks optional globals
and unused tab numbers that return nil. The simulator selects defaults for
`AuctionTabTemplate` on Era and `AuctionHouseFrameDisplayModeTabTemplate` on
Forever. The verifier rejects this baseline for the `audit-fact` control and
exits with status 1. In a separate temporary copy, suppressing the audit fact
with that mutation failed the named `audit` assertion on both clients with
`expected true, got false`. This separate check does not qualify the import.

Live checks remain for the position of the SellThat tab and one server reply
to the Silk Cloth query. This review covers the foundation plan only.
The minimum plan importer for revision 5 is CheckThat 1.4.0. Use the 1.6.0
toolkit for this review. The generated files are `build/sellthat.ct` and
`build/sellthat.probes.ct`. Neither is cleared for tester handoff.

## Optional live probes

Use these commands to test the separate feature plan. Stage fresh copies so that
each review sees only its own scenarios and controls.

```sh
ct test SellThat --tests tests/ct --name 'probe review' \
  --require-scenarios tests/ct/probes.scenarios.json --confidence
(
  set -eu
  stage=$(mktemp -d)
  echo "$stage/build/review.json"
  cp -R SellThat plans "$stage/"
  mkdir -p "$stage/SellThat/tests" "$stage/SellThat/fixtures" "$stage/build"
  cp tests/ct/test_probe_review.lua tests/ct/helpers.lua tests/ct/companion_sample.lua "$stage/SellThat/tests/"
  cp tests/ct/probes.scenarios.json "$stage/SellThat/tests/scenarios.json"
  cp tests/ct/probes.faults.json "$stage/SellThat/tests/faults.json"
  cp tests/fixtures/auctionator.lua "$stage/SellThat/fixtures/"
  cd "$stage"
  ct check-plan SellThat plans/sellthat.probes.yaml \
    --hooks plans/sellthat.hooks.lua --ui-source --category multi \
    --out build/review.json
)
```

**Unverified for handoff.** The simulator matched all automatic cards for
digest `0a607245`, nine of eleven cards on Era and eleven of thirteen on
Forever. The test uses synthetic inventory, balance and invoice notifications.
It initiates no transaction. The player still checks Settings readability
(`st.p1.2`) and the seller invoice before collecting payment (`st.p4.1`).

The full route uses three actions on Era and four actions with one move on
Forever. The Forever multi-auction route includes the original posting and
checks the payment once. The static scan has partial matches on the scan,
posting and invoice or sale strings. Runtime assertions match the new log
prefix. The captured posting check matches the complete event suffix to stay
within the 200-character pattern limit.

Both clients report `PARTIAL`. The scenario now uses the simulator's repair
cursor and mailbox without mocked API returns. It encounters the same template and optional API limits
as foundation. The verifier rejects the `sale-observation` control. Removing
that observation in an isolated copy fails the expected assertion on each
client. Keep the integration stamp unchanged until both reviews qualify.

### Merchant classification follow-up

Both clients reproduced a 300 copper vendor purchase recorded as `other`.
The adapter lost the difference between a successful idle cursor read and a
failed call. It now checks the call result before interpreting the value.
The probe checks a sale, an ordinary purchase and a repair in one visit.
Missing functions, exceptions and unexpected values still give `other`.
CheckThat models the cursor as 1 or nil. The exact native return values
remain unconfirmed. The test makes no live purchase.

## Browser review

Use the CheckThat 1.6.0 source with Playwright and Chromium (see
`docs/visual-setup.md` in that checkout)
and both local Blizzard UI sources. Set `ART` to a private extracted game
directory containing `Fonts/FRIZQT__.TTF`. Keep the generated captures local.

```sh
make visual-plan CT=../wow-checkthat/tools/ct VISUAL_ARGS="--art $ART"
```

The target stages only the windows scenario in a fresh private build folder.
It runs `ct check-plan --visual --ui-source` with the local asset profile.
Read `plans[0].visual.cases` in the printed `review.json` and the adjacent
`review.junit.xml` for individual browser results. Check `ready` separately.
The optional `sellthat.visual.yaml` requires format 2, reader 6 and ctx 9.
Keep it out of the two standard imports.

On 2026-12-19 Chromium 159.0.8154.6 passed all 12 rendered cards for digest
`b1a1e03a` on Era 1.15.9.71313 and Forever 1.60.1.71542. The 20 checks
cover control bounds and pointer targets. Each of the four browser clicks
opened the requested preview and fired one Lua callback. The scenario also
checks the integration switch, Advanced fields, titles, filtered content and
Escape behavior. The player still judges native readability and focus.

For the [minor 14 review](library-verification.md#minor-14-review-733),
the first run detected a change to CheckThat's inputs during verification.
A clean archive of CheckThat `be8e2ed6` ran the final SellThat build with
the same UI sources and local font. All 12 cards and 20 browser checks
passed again. The report showed `visual.complete=true` and `ready=false`.

For [minor 15](library-verification.md#minor-15-review-734), CheckThat
`6fe06ae5` checked digest `b1a1e03a` with input fingerprint
`61ec705bf91dab7857ed07ec855cf352ff1b5bb540d8a9d8a0bfcaf069434b7d`.
All 12 cards and 20 browser checks passed. Both clients retained the
partial baseline described below. The separate stock Auctionator journey
on Era also found [CheckThat #1048](https://github.com/NullStatBonus/wow-checkthat/issues/1048).

**Unverified for handoff.** The windows scenario uses estimated text
measurements and encounters absent optional globals. Both clients report
`PARTIAL`. CheckThat rejects the baseline for the `wrong-preview` control,
so the command exits unsuccessfully even when all browser cases pass. In a
separate temporary copy, reversing the Visible events condition failed the
named `diagnostic status` check on both clients. Keep the old integration
stamp until all applicable checks pass.

**Text and paint remain unverified.** The first review targeted field
labels and preview headings. The capture marks their intrinsic size as an
estimate. CheckThat stopped on Enable CheckThat with an incomplete result.
Separate browser measurements at 1920 × 1080 with the matching Friz font
found a 15-pixel text range inside a 12.09-pixel line box on the price
control and preview buttons. CheckThat reported clipping. The rendered
controls were readable in the screenshots. Keep this discrepancy separate
from native clipping and the passing pointer checks. See the [font
calibration work](https://github.com/NullStatBonus/wow-checkthat/issues/1031).

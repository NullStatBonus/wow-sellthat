# SellThat roadmap

Draft of 31 December 2026, based on SellThat 1.1.0 (`6247944`). The owner decides the order. Version numbers are targets, not promises.
An item marked **New** has no issue yet. Each item still needs an issue and an OpenSpec change before work starts.

After each phase, work stops for review and a playtest. The next phase starts after the owner approves.

## Direction

**SellThat gives one answer for each item, shows why, and later shows if it was right.**

Many addons now compare vendor and auction prices. In the listings we read, none compares its own advice with what the player earned. SellThat already has that record: mail invoices, confirmed vendor payouts and **Plan vs. actual**. The roadmap builds on it and does not copy scanners or posting tools.

## Backlog today

Fifteen open issues on 1 January 2027. Phase 1 is built, except #47 and the owner checks in #3.

| Issue | Subject | State | Phase |
| --- | --- | --- | --- |
| #17 | Two messages as shared notices | Built | 1 |
| #20 | Ledger holdout at completion | Built | 1 |
| #3 | Companion on real computers | Needs the owner's computers. The #19 fix is merged but not released | 1 |
| #44 | Bait listings in Sell | Built | 1 |
| #45 | Pause for Self-Found characters | Built | 1 |
| #46 | Warning for the game's own Sell All Junk | Built | 1 |
| #48 | Buy works right after a scan | Built | 1 |
| #47 | Minimum deposit | Needs a measurement in the game | 1 |
| #43 | Repair at the merchant | Paused by the owner until phase 2 | 2 |
| #38 | Restock overview and shared rules | Bundle and UI decisions open | 2 |
| #39 | Restock tab with the player's list | Needs a live probe of bundle amounts | 2 |
| #41 | Leveling materials from KeepThat | Needs #39 and NullStatBonus/wow-keepthat#118 | 2 |
| #40 | Withdraw from the bank | Needs #39 | 2 |
| #7 | How many posts capture most of the gain | Ready | 3 |
| #42 | Bags full: delete the cheapest junk | Needs a live probe and UI approval | 4 |

Work recorded in the docs without an issue:

- Classic Era timing of money events (`docs/contracts.md`). The windows in `Core/Money.lua` are still provisional.
- Classic Era check that Auctionator reports a finished full scan (`docs/contracts.md`).
- Frame time, memory and saved file size in the live clients (`docs/performance.md`).

## Phase 1: correct on today's clients (1.2.0)

Finish before **4 February 2027**, when Hardcore and Self-Found open on WoW Forever.

| Item | Why | Size |
| --- | --- | --- |
| #48 Buy right after a scan | Top priority from the first playtest. Buy to Vendor blocked Buy for about 30 seconds after a scan. Deals now show first, and single changes no longer read all prices again | M |
| #44 Bait listings in Sell | One very cheap unit can pull a suggested price down. SellThat's protection needs order-book data that only older Companion files have. Use the listing depth from Quick Scan, on both clients | M |
| #45 Self-Found characters | They cannot use the auction house. SellThat has no check for them, so it can hold an item for an auction the character cannot post. Era has this mode already | S |
| #46 The game's own Sell All Junk button | WoW Forever has one. It does not know SellThat's holds or KeepThat's marks. While its question is open, say how many held stacks it would sell. The player answers the question | S to M |
| #47 Minimum deposit | The estimate uses 1 silver. Blizzard announced 1 copper for WoW Forever, and reports differ on whether it is live. Measure on both clients, then change the rule, oracle and calculator together | S |
| #17 Shared notices | Already decided for this release | S |
| #20 Ledger holdout | Later phases depend on the ledger | S |
| #3 Companion checks and release | The #19 fix does not reach players until then | M, owner |
| Era probes listed above | Era results are still pending | S, owner |

**Done when:** a 1-unit bait does not change the suggested price, a Self-Found character sees no auction advice, and the owner has measured the deposit on both clients.

## Phase 2: one stop at the vendor (1.3.0)

Order: #39, then #41, then #40, then #43. Shared rules for restocking are in #38.

**Repairs last (#43).** Paused by the owner on 1 January 2027. No repair work starts before this phase. In the game, SellThat sells junk, then repairs, then buys supplies. So the junk pays for the repair.

- Repair with the player's own gold only, never with the guild bank.
- Not enough gold for everything: spend nothing and say why.
- Check the cost, the gold and the merchant again at the click. Confirm the repair from the exact gold change and a cost of zero.
- Show the repair once in Finance, next to merchant sales.

**Closest Vendor can do the same jobs.** When both addons are installed, each job runs once: SellThat sells junk, Closest Vendor repairs. Each addon does both jobs when it is alone. The two agree through the message bus of LibThatThat. Draft of the message, accepted by the three projects:

- Topic `merchant-job`. Each addon answers, for `sell-junk` and `repair`, if it will do the job on this visit and its state: idle, running, done, skipped or failed.
- A missing answer, a broken answer or a failed job stops the automatic jobs that follow.
- A job that the player turned off in one addon can run in the other one.

**LibThatThat.** The recommendation is that it carries only this message and no code that spends or earns gold. The bus exists since its 1.0.21, so it needs no release. The owner asked earlier for basic functions in LibThatThat (NullStatBonus/wow-libthatthat#158), so the owner decides in this phase, before any repair code starts.

- Probe bundle amounts first. The arithmetic depends on the result.
- Decide the bundle rule and approve the HTML example before visual work.
- #40 can move to a later release. It needs its own place in the UI, because the vendor window is closed at the bank.

**Why here:** the requirements are written and two are high priority. Dedicated restock addons exist, but the one we read from source does not check money, bundle size or bag room first.

**Done when:** one visit never repairs or sells the same thing twice with both addons installed, a list entry is never bought past its target by more than one bundle, never sold by SellThat, and appears once in Finance.

## Phase 3: one answer, with proof (1.4.0)

This phase makes SellThat different. It matters more than any single feature in phases 4 and 5.

| Item | What the player sees | Size |
| --- | --- | --- |
| **New: reason line** | "Sold 7 of your last 10. Price seen today. 9 days of history." Uses data SellThat already keeps | M |
| **New: advice that learns** | When an item earned less than projected, later projections go down. They never go up from this. Needs a minimum sample | L |
| **New: disenchant as a third choice** | Vendor, auction or disenchant. Auctionator's public API gives a disenchant value on both clients. Show it only if the character can disenchant. It is an estimate and never locks or sells an item | M |
| #7 When to stop posting | "First 2 posts add 9g over vendoring. The other 4 add 60s." | S |

**Done when:** each recommendation has a reason with its evidence, and a player can see projected and earned gold for the same item.

## Phase 4: bags and other addons (1.5.0)

| Item | Why | Size |
| --- | --- | --- |
| #42 Bags full | Several addons do this. SellThat's advantage is its protection, so safety comes before speed | M |
| **New: keep and sell lists with import and export** | Common in junk addons. SellThat has Ignore, but no list to share. Import must show a preview and never unlock a protected item | M |
| **New: junk marks in Baganator** | It has a public plugin call for junk. Players then see SellThat's answer in their bags. Check that a mark cannot make another addon sell the item | S |

**Done when:** no protected item can be deleted or sold through a mark, a list or the popup.

## Phase 5: study first (after 1.5.0)

Each one starts as a short study. Drop it if the study does not show a clear gain.

- **Send to an alt.** SellThat counts alt stock already. Advice only: which character can use or disenchant it.
- **Craft or sell the materials.** Many addons cover crafting profit. Only worth it if it reuses the same answer and proof.
- **Summer 2027 profession update on WoW Forever.** Check item data, disenchant values and protected item classes when the test client opens.
- **Routes to a seller of missing items.** Belongs to NullStatBonus/wow-closestvendor#160.

## Not planned

| Idea | Reason |
| --- | --- |
| Own scanner, posting or cancel suite | Auctionator does it, and SellThat complements Auctionator |
| Sharing scans between players | Crowded. It adds trust and privacy problems |
| Gold per hour for farming | Many addons do it |
| Automatic buying or deleting | Unsafe. The game also restricts deletion |
| Market resets | High risk, see `docs/ah-strategies.md` |
| Paid features | Blizzard's addon policy forbids them |

## How SellThat compares

Read on 31 December 2026 from public listings, not tested in game. "Not stated" does not prove that a feature is missing. SellThat's column comes from its code and guide.

| Capability | SellThat 1.1.0 | Others | Result |
| --- | --- | --- | --- |
| Vendor or auction advice | Yes, after fees | Common: [Forever Simple Junk](https://www.curseforge.com/wow/addons/forever-simple-junk), [Mastercraft](https://www.curseforge.com/wow/addons/mastercraft), [Forever Profiteer](https://www.curseforge.com/wow/addons/forever-profiteer) | No longer special |
| Disenchant value | No | Common: Mastercraft, Forever Profiteer, [Copperline](https://www.curseforge.com/wow/addons/copperline-auction-house) on Era | **Gap**, phase 3 |
| Sales ledger | Yes, from invoices | [Journalator](https://www.curseforge.com/wow/addons/journalator), [Midas](https://www.curseforge.com/wow/addons/midas), [Hammerprice](https://www.curseforge.com/wow/addons/hammerprice) | Equal |
| Projected against earned, per pick | Yes | Not stated by any | **Lead**, phase 3 |
| Reason for each held stack | Yes | Not stated by any | **Lead**, phase 3 |
| Payout checked for each vendor sale | Yes | Not stated by any | **Lead** |
| Bait protection when selling | Only with older Companion files. From 1.2.0, with Quick Scan | Auctionator has low-price protection | Closed in phase 1 |
| Repair | No | Common in junk addons | **Gap**, phase 2 |
| Restock | No | [Restocker](https://www.curseforge.com/wow/addons/restocker-classic), [NaowhForever](https://www.curseforge.com/wow/addons/naowhforever) | **Gap**, phase 2 |
| Full-bag delete | No | NaowhForever, [EllesmereUI](https://www.curseforge.com/wow/addons/ellesmereui), [Junkyard](https://www.curseforge.com/wow/addons/junkyard) | **Gap**, phase 4 |
| Shared keep and sell lists | No | [Dejunk](https://www.curseforge.com/wow/addons/dejunk), NaowhForever | **Gap**, phase 4 |
| Classic Era | Yes | Most new advice addons list WoW Forever only | **Opening** |

Players report [junk addons that flagged a quest weapon](https://github.com/Jaliborc/Scrap/issues/329) and [emptied bags into the bank](https://github.com/Jaliborc/Scrap/issues/334). Others warn about [bait auctions](https://www.reddit.com/r/classicwow/comments/1ypy9gx/psa_beware_of_deep_undercut_bait_auctions/). These show real problems, not how common they are.

## Platform dates and facts

| Fact | Certainty |
| --- | --- |
| [Hardcore and Self-Found open on WoW Forever on 4 February 2027](https://blizzardwatch.com/2026/12/17/wow-forever-hardcore-mode-releases-february-4-2027/) | Several news sites |
| [Self-Found blocks auctions, trade and player mail](https://worldofwarcraft.blizzard.com/en-us/news/24056987/wow-hardcore-self-found-mode-now-live) | Blizzard, for Classic Era. News sites say the same for WoW Forever |
| [Minimum deposit of 1 copper moved to 17 November maintenance](https://us.forums.blizzard.com/en/wow/t/2411380) | Blizzard announced it. Players disagree on the result |
| [Patch 1.60.2 is on the test realm](https://warcraft.wiki.gg/wiki/Patch_1.60.2/API_changes) | It adds Self-Found functions. We saw no merchant or mail change there |
| [Spring and summer 2027 content, with a profession update in summer](https://blizzardwatch.com/2026/09/13/world-warcraft-forevers-roadmap-gives-us-ann-idea-expect-rest-2026-summer-2027/) | News report of Blizzard's roadmap |

## Decisions for the owner

1. Approve the order, or move Restock (phase 2) after the proof work (phase 3).
2. Restock bundles: round up, as #38 recommends, or down.
3. Full-bag delete: gray items only, as #42 recommends.
4. Repairs: LibThatThat holds only the shared message, as recommended, or the sell and repair functions too.

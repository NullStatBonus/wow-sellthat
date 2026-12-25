# SellThat — UX brief for Codex

Codex designs SellThat's UX. The prototypes give it a working functional surface built from standard controls; this brief says what the design must achieve. Hand Codex this file, `../wow-keepthat/DESIGN.md` (shared presentation contract v1) and the chosen prototype's `UI/` folder.

## The player and the goal

A player who wants more gold with as little effort and market knowledge as possible. They open the auction house, see what to sell and what to buy, act in one or two clicks, and later see whether it paid.

## Surfaces to design

1. **Sell and Buy to resell** (Report 1). Two pages, not one list: *Sell* lists every owned item in reason groups (bag listing); *Buy to resell* plans purchases from the last full scan inside a budget. Each row: item, quantity, projected profit (rounded down to the silver), margin %, data age, and a badge when the number is provisional (no trend yet) or uses the worst-case 15% cut (unknown house). Four decisions stay apart: **bag listing** (every owned item is listed), **money qualification** (profit and return goals), **trust** (one rule: observed price days in the lookback are at least the player's `minPoints`; equality passes) and **permission to recommend** (action, Sell next, mark, tooltip, buy plan, shopping list: money qualification and trust both pass). Rows below the trust rule sit in a counted *Waiting for price days* disclosure and offer inspection only. There is no Show hidden check box.
2. **Results report** (Report 2). Gold over time (per character and realm total, with the characters it includes named) and projected against realized profit over matched postings, with unmatched sales shown apart.
3. **Auction house tab or panel.** Both reports inside the auction house window, with one action per row: *Sell* (hand the item to Auctionator's Selling tab) or *Buy* (Auctionator search or shopping list). Never post or buy for the player: Blizzard allows only player-initiated hardware events, and the brief wants no automation of protected actions.
4. **Standalone window** (`/st`), the same reports, read-only outside the auction house.
5. **Tooltip line** and **bag item mask** for opportunities, visually distinct from KeepThat's hoard marks when both are installed (KeepThat purple/green; SellThat must not collide).
6. **Scan reminder**: when the auction house opens and the last full scan is older than the setting (default 24 h) or unknown; once per visit; one action that starts Auctionator's full scan.
7. **Settings**: minimum margin %, minimum profit (gold), data age limits, reminder hours, mask and tooltip on/off.

## Constraints

- Shared presentation contract v1: native Blizzard/Ace controls, pure-black persistent surfaces, color with a name, ASD-STE100 help text, no new fonts.
- Show the source and age of every number. Never show a projection from stale data.
- Two clients: Classic Era (legacy AH frame) and WoW Forever (`AuctionHouseFrame`, `C_AuctionHouse`).
- Auctionator owns scanning and posting. SellThat adds a tab or panel; it never replaces Auctionator's frames.

## What Codex returns

Screen layouts for each surface on both AH frames, row and badge design, empty and error states (Auctionator missing, no scan, stale scan, nothing qualifies), the copy for each state, and the placement of the AH tab. Implementation follows in this repository.

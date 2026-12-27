# SellThat Store Listing

## Store copy

**Project name:** `SellThat`

**Summary:**
Safe vendor selling and conservative Auction House trading for Classic Era and WoW Forever, with verified receipts and profit tracking.

**Description:**

![SellThat Banner](https://raw.githubusercontent.com/NullStatBonus/wow-sellthat/main/docs/images/sellthat-banner.png)

**SellThat** shows what to vendor, what to list, and what to buy for resale in Classic Era and WoW Forever. You confirm every auction action yourself.

![SellThat's two independent modes: Vendors and Auction House](https://raw.githubusercontent.com/NullStatBonus/wow-sellthat/main/docs/images/sellthat-modes-guide.png)

Vendors reviews and sells bag stacks at merchants; Auction House finds what to list and buy for resale and tracks the gold. Both start on, and either works without the other.

**Vendors**
- **Tabs:** Junk, Profitable, Held, and Sold. Held says why a stack stays and what to do next.
- **Protection:** Quest items, quest starters, ammo, reagents and profession items are never Junk. Judged sales are marked **Check**.
- **Optional auto-sell:** Off by default; sells cleared Junk with verified gold receipts.

**Auction House**
- **Conservative pricing:** Weighs vendor vs. auction returns after fees, deposits, and cost, filtering market traps.
- **Guided workflow:** Stages items for review; builds flip and below-vendor shopping lists.
- **Profit tracking:** Compares expected with earned gold. Also totals the gold of your characters on the realm.

**Optional companions**
- **Auctionator:** Live scans, Selling staging, and shopping lists.
- **SellThat Companion:** Desktop app (macOS, Windows, Linux) that adds WoW Forever market history through a data source plugin. Download it from GitHub Releases, add a plugin, sync, then reload the game.
- **KeepThat:** Locks items you marked to keep from SellThat actions.

**Install**
1. Install **SellThat** via CurseForge or Wago, or extract `SellThat/` into `Interface/AddOns/`.
2. Visit a vendor for Junk checks, or run an Auctionator Full Scan (on WoW Forever you can also sync with SellThat Companion) for auction prices.
3. Open SellThat from the minimap button, the Auction House tab, or `/st`.

**Languages:** English, German, French, Spanish, Russian, and Simplified Chinese.

**Bugs:** Report issues on [GitHub](https://github.com/NullStatBonus/wow-sellthat/issues) with your client, addon version, steps, and a snapshot from Settings -> About.

**Credits:** The Companion and the game show the credit of the data source plugin that you use.

## Upload details

| Field | Value |
|---|---|
| Clients | Classic Era (`11509`), WoW Forever (`16001`) |
| Categories | Main: Auctions & Economy; Additional: Bags & Inventory, Professions, Miscellaneous |
| License | MIT. Embedded: LibThatThat-1.0 (MIT) and LibStub (public domain) |
| Release file | The checked ZIP from the GitHub release. Select the client patches you tested, not the TOC interface numbers |
| Optional dependencies | Auctionator, KeepThat |
| Links | [Source](https://github.com/NullStatBonus/wow-sellthat) · [Issues](https://github.com/NullStatBonus/wow-sellthat/issues) · [Guide](https://github.com/NullStatBonus/wow-sellthat/blob/main/docs/user-guide.md) · [Releases](https://github.com/NullStatBonus/wow-sellthat/releases) |
| Logo / Avatar | [sellthat-purse.png](https://raw.githubusercontent.com/NullStatBonus/wow-sellthat/main/docs/images/sellthat-purse.png) (square PNG) |
| Banner | [sellthat-banner.png](https://raw.githubusercontent.com/NullStatBonus/wow-sellthat/main/docs/images/sellthat-banner.png) |
| Modes diagram | [sellthat-modes-guide.png](https://raw.githubusercontent.com/NullStatBonus/wow-sellthat/main/docs/images/sellthat-modes-guide.png) (source: `docs/images/sellthat-modes-guide.svg`) |
| Artwork | Original. No game art, Blizzard screenshots, or copyrighted characters |

## Before the first upload

- Make the repository public. The raw image links do not load while it is private.
- Verify that all public repository, issue tracker, guide, and release links work.
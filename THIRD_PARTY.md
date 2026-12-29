# Third-Party Credits and Data Sources

SellThat uses the following libraries and tools:

## Market Data (SellThat Companion)
SellThat includes no market data source. Each data source plugin names its own credit and link, and the Companion and the game show both.

## Plugin Sandbox (SellThat Companion)
- **[Luau](https://luau.org)** — MIT © Roblox Corporation. Based on Lua, MIT © Lua.org, PUC-Rio.
- **[mlua](https://github.com/mlua-rs/mlua)** — MIT. Rust bindings for Luau.

## Embedded Addon Libraries
- **LibStub 2** — Public domain. The notice is in `SellThat/Libs/LibStub/LibStub.lua`.
- **LibThatThat-1.0 minor 21** — MIT © 2026 NullStatBonus. See the [license](SellThat/Libs/LibThatThat-1.0/LICENSE). Revision [`2868f3500c24a45bf3325809611cee1a9c581f17`](https://github.com/NullStatBonus/wow-libthatthat/tree/2868f3500c24a45bf3325809611cee1a9c581f17).

The package does not include Ace3 or CallbackHandler.

The themes of LibThatThat use the colors of [Gruvbox](https://github.com/morhetz/gruvbox), [Nord](https://www.nordtheme.com), [Everforest](https://github.com/sainnhe/everforest), [Catppuccin](https://github.com/catppuccin/catppuccin) and [Solarized](https://github.com/altercation/solarized). All are MIT. The Companion has a copy of these colors in `companion/src/gui/theme.rs`.

| File | SHA-256 |
| --- | --- |
| LibStub.lua | `26401bc42c26d1d1b6f7ad9410aa464edcbe4d32d74ebadeeecd8c0110236f7d` |
| LibThatThat-1.0.lua | `dfe099cb028ce00de70d0a030cbb705d3908d2154b1603730e9826d5950b33a7` |
| LICENSE | `97c6dbe62f6bdf1e6ef47d2a4a62d23536352e3b8361056fe184a61510d24e36` |
| Versions.lua | `8535355b82169a5bf59e5ddbdcc804b3b48fff1e8215d6534cadc707aa2342d2` |

To update the library, follow "Inventory and rollback" in [library verification](docs/library-verification.md). Run `python3 tools/library_pins.py` to regenerate [the inventory](SellThat/Libs/LibThatThat-1.0/Versions.lua), then update this table and the G6.10 digest.

The [Profiles HTML review](docs/mockups/st73-16.html) adapts German labels from LibThatThat 1.0.16 (MIT).

## Generated Static Game Data
- **Profession and class tools** (`tools/tool_inputs.json` → `SellThat/Data/ToolData.lua`): item IDs that SellThat never treats as Junk. The list is the owner's decision.
- **Classic Era NPC Vendor Sell Prices & Limited-Stock Recipes** (`tools/vendor_inputs.json` → `SellThat/Data/VendorData.lua`) — Curated Classic Era 1.15.x / WoW Forever static NPC vendor sell values and limited-stock recipe catalog; live in-game `GetItemInfo` sell prices always take priority when cached.

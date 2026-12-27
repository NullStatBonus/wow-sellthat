# Third-Party Credits and Data Sources

SellThat uses the following libraries and tools:

## Market Data (SellThat Companion)
SellThat includes no market data source. Each data source plugin names its own credit and link, and the Companion and the game show both.

## Plugin Sandbox (SellThat Companion)
- **[Luau](https://luau.org)** — MIT © Roblox Corporation. Based on Lua, MIT © Lua.org, PUC-Rio.
- **[mlua](https://github.com/mlua-rs/mlua)** — MIT. Rust bindings for Luau.

## Embedded Addon Libraries
- **LibStub 2** — Public domain. The notice is in `SellThat/Libs/LibStub/LibStub.lua`.
- **LibThatThat-1.0 minor 20** — MIT © 2026 NullStatBonus. See the [license](SellThat/Libs/LibThatThat-1.0/LICENSE). Revision [`b24279a64ba6f6690e9a47c4b396b2594da79d22`](https://github.com/NullStatBonus/wow-libthatthat/tree/b24279a64ba6f6690e9a47c4b396b2594da79d22).

The package does not include Ace3 or CallbackHandler.

The themes of LibThatThat use the colors of [Gruvbox](https://github.com/morhetz/gruvbox), [Nord](https://www.nordtheme.com), [Everforest](https://github.com/sainnhe/everforest), [Catppuccin](https://github.com/catppuccin/catppuccin) and [Solarized](https://github.com/altercation/solarized). All are MIT. The Companion has a copy of these colors in `companion/src/gui/theme.rs`.

| File | SHA-256 |
| --- | --- |
| LibStub.lua | `26401bc42c26d1d1b6f7ad9410aa464edcbe4d32d74ebadeeecd8c0110236f7d` |
| LibThatThat-1.0.lua | `517cb28f823a4c9cbe41143477a0baf42ac516fd7bcdf32bcf44358af1716a6d` |
| LICENSE | `97c6dbe62f6bdf1e6ef47d2a4a62d23536352e3b8361056fe184a61510d24e36` |
| Versions.lua | `4f3fba414c6f6bfbf38d42e86d935787788c06b56e1a520778c67b8d2b9efd7f` |

To update the library, follow "Inventory and rollback" in [library verification](docs/library-verification.md). Run `python3 tools/library_pins.py` to regenerate [the inventory](SellThat/Libs/LibThatThat-1.0/Versions.lua), then update this table and the G6.10 digest.

The [Profiles HTML review](docs/mockups/st73-16.html) adapts German labels from LibThatThat 1.0.16 (MIT).

## Generated Static Game Data
- **Profession and class tools** (`tools/tool_inputs.json` → `SellThat/Data/ToolData.lua`): item IDs that SellThat never treats as Junk. The list is the owner's decision.
- **Classic Era NPC Vendor Sell Prices & Limited-Stock Recipes** (`tools/vendor_inputs.json` → `SellThat/Data/VendorData.lua`) — Curated Classic Era 1.15.x / WoW Forever static NPC vendor sell values and limited-stock recipe catalog; live in-game `GetItemInfo` sell prices always take priority when cached.

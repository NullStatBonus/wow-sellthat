SellThat Companion is an optional desktop app. It adds WoW Forever auction price history to the [SellThat](https://github.com/NullStatBonus/wow-sellthat/releases/latest) addon.

## Before you download

- **You need a data source plugin.** The Companion has no data source of its own, and none is included. Without a plugin, it cannot sync prices. The [example plugin](https://github.com/NullStatBonus/wow-sellthat/blob/main/companion/plugins/example) uses invented prices. To write your own, read the [plugin spec](https://github.com/NullStatBonus/wow-sellthat/blob/main/companion/plugins/spec/v1/README.md).
- **WoW Forever only.** The Companion cannot sync Classic Era prices. On Classic Era, use Auctionator scans.
- **These builds are not signed.** Windows and macOS can show a security warning the first time you open the app. Download it only from this page.

## Which file

| Computer | File |
| --- | --- |
| Windows (64-bit) | `sellthat-companion-windows-x86_64.zip` |
| Mac with Apple chip | `sellthat-companion-macos-arm64.tar.gz` |
| Mac with Intel chip | `sellthat-companion-macos-x86_64.tar.gz` |
| Linux (64-bit) | `sellthat-companion-linux-x86_64.tar.gz` |

This page has only the Companion. Get the addon from the link above.

## Start

1. Unpack the file and open the Companion.
2. Choose your `Interface/AddOns` folder and your market.
3. Select **Open plugins folder** and put your plugin folder there.
4. Choose the plugin under **Data Source**. Check its web hosts, then allow them.
5. Select **Sync Now**. Then type `/reload` in the game.

**Background refresh** is optional. Turn it off before you delete the Companion.

The [Companion guide](https://github.com/NullStatBonus/wow-sellthat/blob/main/companion/README.md) has more details. Report problems in [Issues](https://github.com/NullStatBonus/wow-sellthat/issues).

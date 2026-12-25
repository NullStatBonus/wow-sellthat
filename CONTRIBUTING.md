# Contributing

SellThat is a WoW addon (Lua) for Classic Era and WoW Forever, with an optional desktop Companion (Rust). It helps players decide what to vendor, auction and resell.

## Ways to help

- **Report a bug.** Type `/st log`, open **Support summary** and copy the text. Read it before you post it. Add your client, the addon version and the steps to repeat the problem.
- **Report a held item.** If SellThat keeps an item you expected it to sell, include the item name, the reason shown in **Held** and your **Junk sales** settings.
- **Build something.** Open an issue first, so we agree on the approach.
- **Report a vulnerability** in private. See [SECURITY.md](SECURITY.md).

Do not post saved variables files, account names or API keys.

## Setup

1. Link or copy `SellThat/` into `Interface/AddOns` of the `_classic_era_` or `_forever_` folder.
2. Install [LuaJIT](https://luajit.org), Python 3, and Conftest or OPA. Install Rust if you change the Companion.
3. For fake-client tests, check out [CheckThat](https://github.com/NullStatBonus/wow-checkthat) at the commit pinned in `.github/workflows/ci.yml` and install its `requirements.txt`.

```
make test-fast FOCUS=layout               # one unit test file
make test                                 # all unit tests
make check                                # packaging, Rules copy and policy checks
make test-ct CT=/path/to/checkthat/tools/ct   # both simulated clients
make mutate                               # required when Rules.lua changes
make check-companion                      # Rust tests
```

## Rules for changes

- **Money has one source.** Only `SellThat/Model/Rules.lua` calculates fees, trends, profit and margins. Change `openspec/specs/profit-rules/spec.md` first, then `tools/oracle.py`, then `shared/Model/Rules.lua` and its copy in `SellThat/Model/`.
- **Behavior is specified** in `openspec/specs/`. A behavior change goes through an OpenSpec change. A fix that restores specified behavior needs only a test that fails without it.
- **Game calls stay in `Core/Adapter*.lua`.** `Model/` and `Data/` are plain Lua.
- **Integrations are optional.** The addon must work when each one is missing or fails.
- **Text is translated.** Write `L["The whole English sentence"]` and update every language. See [localization](docs/localization.md).
- **New addon files** go in both TOC files in the same order.

[AGENTS.md](AGENTS.md) has the full conventions.

## Pull requests

Make one logical change. Link the issue. An "old issue" or "old PR" number in the docs belongs to the private repository that SellThat came from. Say what changed, why, and how you tested it. Add screenshots for visible changes, without character names.

## License

You agree that your contribution uses the project's [MIT license](LICENSE).

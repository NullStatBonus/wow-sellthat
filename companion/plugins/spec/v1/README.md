# SellThat Companion plugin spec, API 1 (draft)

A plugin tells SellThat Companion where to get auction prices for WoW Forever. It is a folder with two files:

- `plugin.json`: who you are, which web hosts you use and how often a sync may run.
- `source.lua`: one function, `fetch(market, host)`, in [Luau](https://luau.org).

Start from [`plugins/example`](../../example). It shows every step with invented prices.

## The files to build against

| File | Use |
| --- | --- |
| [`manifest.schema.json`](manifest.schema.json) | JSON Schema for `plugin.json`. Add `"$schema"` to your file to check it in an editor. |
| [`api.json`](api.json) | Functions, row fields, units, limits, sandbox and error codes. |
| [`types.luau`](types.luau) | Luau types for `market`, `host` and the result. |
| [`cases.json`](cases.json) | Manifests, rows and scripts with the result that a host must give. |

These files are the rules. The Companion reads its manifest checks and limits from them, and its tests run every case. This page only explains them.

## What fetch does

1. Read `market`: `flavor`, `region`, `ruleset` and `faction`. Map them to the names that your source uses.
2. Call `host.get_json(url, query)` for each reply that you need.
3. Call `host.emit(...)` once for each item and day. Send raw values. Do not average or round prices.
4. Return `{ label = "...", warning = "..." }`, or nothing.

Prices are copper for one item, and time is Unix seconds. Leave out what your source does not know. Never send 0 or a guess for it.

**Watch for null.** A JSON `null` arrives as `host.null`, and Lua treats that as true. Compare with `host.null` before you use a value that can be null. A row that contains it is skipped as bad.

## What the host does

It picks the price, drops bad rows, joins days and writes the game file. `host_rules` in `api.json` lists the exact rules. If a sync fails, the old prices stay.

## Test your plugin

Save each reply as `<last part of the address>.json` in a folder, and the time of the recording in `now.txt` as Unix seconds. Then nothing goes online:

```
sellthat-companion plugins check my-plugin --json
sellthat-companion plugins check my-plugin --replay my-recordings --json
```

`check` never writes prices. To use the plugin, put its folder in the `plugins` folder that `sellthat-companion plugins list` shows. The folder name must be the plugin ID. Then run `sellthat-companion plugins use my-plugin`.

With `--json`, a failure is `{"ok": false, "code": "...", "message": "..."}`. The codes are in `api.json`.

## How the host protects your source

A plugin cannot turn these off. `provider_care` in `api.json` lists the exact rules.

- It waits between syncs and between requests, and it uses one open connection.
- It asks for each address once in a sync, and it does not download an unchanged reply again.
- It stops when the source answers 429 or 503, and it follows `Retry-After`.
- It waits longer after each failed sync. It never tries a request again by itself.

You can help: make few requests, set `min_interval_minutes` to the time in which your source really changes, and send `ETag` headers if you run the source.

## Your duties

Follow the terms of your source. Give the credit line and the link that it asks for. SellThat shows both to the player.

## Versions

A change that can break a plugin gets a new `api` number and a new folder next to `v1`. New optional fields can be added to API 1.

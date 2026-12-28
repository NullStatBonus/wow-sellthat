# Performance: merchant visits

## Measured offline

Addon code of version 1.0.1, CheckThat fake client, Classic Era 11509 and WoW Forever 16001.
The tests are in `tests/perf/test_merchant_perf.lua` and `tests/perf/test_junk_rules_perf.lua`:

```sh
ct test SellThat --tests tests/perf --name perf119 --client both
```

Bags: 160 slots (16 and four times 36), one item per slot, eight item kinds, auto-sell on.
The test opens the visit 5 times. These values are the same at visit 3 and visit 5, and on both clients:

| Per visit | Value |
| --- | --- |
| Stacks sold | 52 (40 Junk, 12 judged) |
| Timers scheduled | 200, none left after the merchant closes |
| `JunkSignal` calls | 312 |
| Bag slot reads (`GetContainerItemInfo`) | 35,592 |
| New frames after visit 1 | 0 |
| Saved data outside the log | 70 tables, 488 entries |
| Log lines after 5 visits | 11 (limit 200) |

Tables reachable from the addon namespace did not grow: 799,304 on Era and 1,135,527 on Forever, at CheckThat's offline
level 11. These include the bundled data and Blizzard's own UI code.

Runs of 20 visits at level 11 gave the same values at each visit from visit 3 on. The test stops at visit 5 because
CheckThat allows 300 seconds for one file.

On Forever at level 10 and later, the test needs a CheckThat with the fix from wow-checkthat pull request 1197. Without
it, CheckThat keeps a new placeholder frame for each call of some widget methods, and the test reads that as growth.

Every sale reads all bags again to check the stack and the payout. Bag reads therefore grow with sales times slots.

| Rule | Input | Work |
| --- | --- | --- |
| `JunkSignal` | 30 days of 100 and of 200 listings | one price check per listing, at most 31 medians and 31 projections |
| `NoAuctionValue` | 3 sources of 1,000 and of 2,000 observations | one price check per observation, one median |

Not measured offline: time, memory in bytes, and saved file size. The fake client cannot show what the game client costs.

## Still to measure in the live clients

Do each step on Classic Era and on WoW Forever. Record the client build, the number of used bag slots and the values.
These steps are not yet run; if a function is missing on a client, record that.

1. **Frame time.** Fill your bags and include 20 or more gray stacks. Turn on automatic sales. Run this once:
   `/run local f,m=CreateFrame("Frame"),0 f:SetScript("OnUpdate",function(_,e) if e>m then m=e print(math.floor(e*1000).." ms") end end)`
   Wait until no new line appears and note the last value. Open the merchant. Note each new, higher value.
   Repeat with SellThat disabled to compare. `/reload` removes the counter.
2. **Memory.** Run this after login, after visit 5 and after visit 20:
   `/run collectgarbage() UpdateAddOnMemoryUsage() print(GetAddOnMemoryUsage("SellThat").." KB")`
   The value after visit 20 should be close to the value after visit 5.
3. **Saved file size.** Log out. Note the size of `WTF/Account/<account>/SavedVariables/SellThat.lua`.
   Do this after one scan day and again after 14 and 30 days of normal play. Do not attach the file to an issue.
4. **Merchant responsiveness.** With full bags, open and close the merchant 20 times. Note any stutter, Lua error
   or sale that continues after the window closes.

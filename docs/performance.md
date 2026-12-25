# Performance: merchant visits

## Measured offline

Addon code of version 0.37.0, CheckThat fake client, Classic Era 11509 and WoW Forever 16001.
The tests are in `tests/perf/test_merchant_perf.lua`:

```sh
ct test SellThat --tests tests/perf --name perf119 --client both
```

Bags: 160 slots (16 and four times 36), one item per slot, eight item kinds, auto-sell on.
The visit was opened 20 times. These values were the same at visit 5 and visit 20, and on both clients:

| Per visit | Value |
| --- | --- |
| Stacks sold | 52 (40 Junk, 12 judged) |
| Timers scheduled | 199, none left after the merchant closes |
| `JunkSignal` calls | 292 |
| Bag slot reads (`GetContainerItemInfo`) | 35,572 |
| New frames after visit 5 | 0 |
| Saved data outside the log | 50 tables, 428 entries |
| Log lines after 20 visits | 26 (limit 200) |

Tables reachable from the addon namespace did not grow: 300,174 on Era and 381,113 on Forever. These include the bundled data.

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

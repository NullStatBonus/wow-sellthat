# Buy right after a scan

## Why

After a scan, Buy to Vendor started three more full price passes and disabled Buy for about 30 seconds (#48).

## What changes

- A full pass checks vendor deals and listed flips first. Buy works after that part.
- A live price, a learned vendor price or a shopping search updates only its own items.
- A finished scan restarts a running pass. Opening the auction house again repeats nothing.
- Quick Scan starts with the purchases of the open Buy page and shows each result.

## Out of scope

Any change to fees, profit or margins, and automatic purchases.

## Impact

Specs: guided-trading, profit-rules. Part of the unreleased version 1.2.0.

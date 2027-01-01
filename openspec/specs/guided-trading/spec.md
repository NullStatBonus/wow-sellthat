# guided-trading Specification

## Purpose
Guide players through profitable trading decisions and distinguish measured results from forecasts.

## Requirements

### Requirement: Daily trading guidance
The report SHALL show the next trading action and identify personal, external and speculative demand. Speculative trades SHALL stay outside default recommendations.

#### Scenario: Price history only
- **WHEN** a resale has no sales evidence
- **THEN** the player can inspect it separately from recommended purchases

### Requirement: Strategy feedback
The report SHALL use recorded outcomes to compare strategies and flag slow inventory.

#### Scenario: Unresolved purchase
- **WHEN** inventory is still held
- **THEN** the report separates its cost from closed results

### Requirement: Live trades respect resale limits
Live resale buyouts and ending bids SHALL require measured demand and fit the position limit after held lots. Profit and margin SHALL use the same estimated deposit burn.

#### Scenario: A stack exceeds the remaining position
- **WHEN** only one more unit fits and the listing sells two together
- **THEN** SellThat excludes the resale listing and can still show a qualifying vendor exit for both units

### Requirement: Reconcile vendor payouts
SellThat SHALL verify the purse gain against the vendor value of items removed at the merchant before booking the sale. Purchased units from additional invoices SHALL count when sold without expanding the planned sell queue.

#### Scenario: Two purchases sold together
- **WHEN** three planned units and four more invoiced units sell together for the exact vendor payout
- **THEN** the ledger deducts both purchase costs and reports all seven units once

#### Scenario: Missing payout
- **WHEN** a purchased item leaves the bags at the merchant without a matching purse gain
- **THEN** the ledger records no vendor profit

### Requirement: Vendor stock at the quoted price
The vendor plan SHALL limit its quantity to the observed stock at the lowest price when known. Higher prices and other markets SHALL NOT supply units for that price.

#### Scenario: Thin lowest price
- **WHEN** three units are available at the quoted price and the player plans ten
- **THEN** the plan shows the cost and profit for three units

### Requirement: Stable lists during price updates
Background price checks SHALL keep the last completed list visible for the same day, market and settings. A completed scan SHALL replace it even when no deals remain.

#### Scenario: Item information arrives during a scan
- **WHEN** a bag refresh occurs before the last batch of prices is ready
- **THEN** the open tab retains its existing rows until the completed results replace them

### Requirement: Live changes and progress
While the auction house and report are open, Live Changes SHALL rotate throttled searches for vendor opportunities and priority items. The report SHALL show price changes, newly profitable picks and lost deals. It SHALL show progress during Quick Scan and list refreshes. Unanswered queries SHALL NOT count as removed listings.

#### Scenario: A price falls below vendor value
- **WHEN** an item near vendor value receives a cheaper live quote that qualifies for the vendor plan
- **THEN** the changes list shows its old and new price and the new opportunity without requesting a full scan

#### Scenario: A batch is still running
- **WHEN** a targeted check receives only some replies
- **THEN** the report shows the reply count and batch size while retaining the previous list

### Requirement: Shared trading report
The window and auction tab SHALL use a Settings-style sidebar or compact page selector and a stable item list with a reason-first inspector. Opening /st SHALL lead to Today with task reasons. The report SHALL distinguish projected gains from realized gold.

#### Scenario: Review a stack
- **WHEN** a player selects a different item
- **THEN** the inspector changes without expanding the list row and preserves chart ranges and item actions

#### Scenario: Narrow report
- **WHEN** the list and inspector cannot fit side by side
- **THEN** the inspector remains scrollable below the list

### Requirement: Confirmed posting review
The auction house SHALL offer a compact sell bar subject to the saved visibility setting. SellThat SHALL review the next eligible stack after a player confirms a staged post without placing an order.

#### Scenario: Pending or cancelled sale
- **WHEN** the player stages an item without confirmation
- **THEN** the report does not switch to the next selection

#### Scenario: Successful handoff
- **WHEN** the game confirms the staged post
- **THEN** SellThat selects the next eligible stack for review or shows the remaining Sell state if none qualifies

### Requirement: Today task spacing

Today SHALL present equal cards for selling, vendor purchases and resale, stacking them when three columns cannot fit. Each card SHALL keep its action next to the pick, distinguish the queue projection from the individual gain and explain empty routes. The first available task SHALL stand out unless a scan has priority. A separate summary SHALL show funds, holdings and realized seven-day flip results.

#### Scenario: Resize the report

- **WHEN** the space available to each column falls below 176 units
- **THEN** the cards stack and all actions and summary values remain reachable by scrolling

#### Scenario: Only vendor deals qualify

- **WHEN** the vendor route has an eligible pick and both other routes are empty
- **THEN** the vendor card is emphasized and both empty cards retain their reasons and review controls

#### Scenario: Return from Live Changes

- **WHEN** the player switches from Today to Live Changes and back
- **THEN** Live Changes keeps its list and Today restores its responsive cards

#### Scenario: Resize a large window

- **WHEN** the report grows beyond the minimum three-column width
- **THEN** each card takes one third of the space between gaps and its action stays aligned with its text

### Requirement: Inspector text fits the auction house

The inspector SHALL wrap and remeasure its text for the available width and include every line in the scroll range.

#### Scenario: Replace short text with a long explanation

- **WHEN** a player selects a different item at the auction house
- **THEN** the previous text height does not limit the new explanation and the last line is reachable

### Requirement: Safe auction handoff
Staging SHALL verify the unlocked bag stack, use only auction placement actions and verify the resulting item and quantity. It SHALL never use or post the item.

#### Scenario: Sell destination unavailable
- **WHEN** the modern handoff fails or the legacy sell pane cannot be verified
- **THEN** the player receives manual instructions without a bag use action

### Requirement: Collection evidence
Each take SHALL require a decrease in matching outstanding attachments or proceeds. Expired and cancelled auctions SHALL require trusted mail before releasing stock and booking the lost deposit.

#### Scenario: Unrelated removal
- **WHEN** an unrelated inbox message disappears while payment remains attached
- **THEN** no sale enters the ledger

#### Scenario: Identical invoices
- **WHEN** two identical payments disappear after two distinct takes
- **THEN** each collected payment receives one receipt

### Requirement: Overlapping post requests
Overlapping requests SHALL reject duplicate success signals from other event channels and reserve only confirmed quantities.

#### Scenario: Second post fails
- **WHEN** the first post generates both created and system confirmations and the next queued post fails
- **THEN** only the first post reserves stock

### Requirement: Delayed merchant payment
A merchant sale SHALL match the same visit's inventory loss and exact purse gain in either event order, independent of the companion window.

#### Scenario: Delayed balance
- **WHEN** a purchased stack leaves first and its payment follows within the confirmation window
- **THEN** the ledger records the sale and the original cost once

### Requirement: Buy works right after a scan
A full price pass SHALL first rate the items whose Auctionator price is below their known vendor price and the flips listed now. It SHALL publish those rows and enable Buy before it rates the other items. The final rows SHALL equal the rows of one uninterrupted pass over the same prices. A confirmed full scan during a pass SHALL restart the pass.

#### Scenario: Deal in a large scan
- **WHEN** a full scan of 8,000 items ends and one item costs less than a vendor pays
- **THEN** the item is listed and Buy works while the rest of the pass goes on

#### Scenario: Newer scan
- **WHEN** a full scan ends while a pass still reads older prices
- **THEN** the older pass publishes nothing more, and the list shows the new prices

### Requirement: New evidence updates only its items
A live search result, a learned vendor price or the prices of a shopping search SHALL change only the rows of those items. They SHALL NOT start a full pass. A newer result SHALL win over an older one. Opening the auction house again with no new scan SHALL NOT start a full pass.

#### Scenario: Live price above the vendor price
- **WHEN** a live search finds a listed vendor deal above its vendor price
- **THEN** that deal leaves the list and no other item is rated

#### Scenario: Shopping search
- **WHEN** Auctionator reports the prices of a shopping search
- **THEN** SellThat updates the items of that search and Buy stays enabled

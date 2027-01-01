## ADDED Requirements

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

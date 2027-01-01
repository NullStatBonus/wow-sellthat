## MODIFIED Requirements

### Requirement: Manual bag queries
Manual Quick Scan SHALL first query the purchases listed on the open Buy page. It SHALL then query each distinct unbound bag item the client can search, then the remaining priority items. Each complete result SHALL show in the lists before the scan ends.

#### Scenario: More than 30 items
- **WHEN** the player starts Quick Scan with 31 distinct searchable bag items and one is pinned
- **THEN** the queue includes all 31 once and leaves the last full scan time unchanged

#### Scenario: Quick Scan from Buy to Vendor
- **WHEN** the player starts Quick Scan on Buy to Vendor with two listed deals
- **THEN** SellThat checks the two deals before the bags

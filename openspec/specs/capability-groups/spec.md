# capability-groups Specification

## Purpose

Let players choose merchant tools, auction tools or both while retaining shared market evidence and item protections.

## Requirements

### Requirement: Independent feature groups
SellThat SHALL enable Vendors and Auction House by default and preserve subordinate preferences when a group is disabled.

#### Scenario: Vendors off
- **WHEN** Vendors is off with automatic gray sales configured
- **THEN** no merchant review or sale runs, including pending actions

#### Scenario: Auction House off
- **WHEN** Auction House is disabled
- **THEN** trading views, requests, suggestions and reminders stop and the report shortcut opens Settings

### Requirement: Shared evidence
Both groups SHALL retain access to enabled market and KeepThat integrations independently of the other group.

#### Scenario: Current Companion quote
- **WHEN** Auctionator has no quote today for a non-Junk and Companion has one
- **THEN** vendor review uses the current Companion price with normal history and protection checks

#### Scenario: Protected gray
- **WHEN** Auction House is off and a Junk candidate has verified demand, sustained market activity, ineligible equipment, fails a check or has a KeepThat lock
- **THEN** automatic vendor sales skip it

### Requirement: Finance source comparison
The shared Finance view SHALL show recorded vendor and auction cash flow separately from matched profit. Its standalone window SHALL start at 46% of available width, bounded to 620–820 UI units where space permits, with the existing height.

#### Scenario: Standalone comparison
- **WHEN** the player opens the standalone report
- **THEN** Finance starts on Both with merchant sales, purchases and repairs alongside auction sales, purchases, fees and deposit returns
- **AND** unrelated gold and unrecorded gaps stay out of these totals

#### Scenario: Auction host
- **WHEN** the player opens the SellThat auction tab
- **THEN** Finance starts on Auction House alone
- **AND** an explicit source choice lasts through refreshes, resizes and page changes in the same host

#### Scenario: No matched flips
- **WHEN** recorded gold changes exist without a matched flip
- **THEN** Finance shows recorded net gold and distinguishes missing profit evidence from zero net

### Requirement: Settings organization
Home SHALL show the group switches side by side at standard width and place Strategy and its preview immediately below when trading is enabled.

#### Scenario: Feature settings
- **WHEN** a player opens Vendors or Auction House
- **THEN** that page shows the corresponding preferences, with gray protection thresholds initially collapsed on Vendors

#### Scenario: Display settings
- **WHEN** a player opens Appearance
- **THEN** minimap, tooltip and bag mark preferences appear alongside the visual settings

### Requirement: Self-Found characters
SellThat SHALL pause every Auction House feature while the client reports that the character is Self-Found. It SHALL read the state live, SHALL NOT change the saved Auction House setting, and SHALL treat a missing, failed or different answer as a normal character. Home SHALL say that the feature is paused when the saved setting is on.

#### Scenario: Self-Found character
- **WHEN** the character is Self-Found and Auction House is on
- **THEN** trading views, scans, suggestions and reminders stop, a trading command says why, and the saved setting stays on

#### Scenario: Another character
- **WHEN** a normal character uses the same profile
- **THEN** every Auction House feature works as before

#### Scenario: Unknown state
- **WHEN** the client has no answer or the call fails
- **THEN** SellThat treats the character as normal

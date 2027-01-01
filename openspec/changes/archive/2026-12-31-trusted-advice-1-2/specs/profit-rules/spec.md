## ADDED Requirements

### Requirement: Bait listing
`Rules.SkipBait(rows, current)` SHALL return the next price and the bait units when the cheapest listing of one complete direct search is a bait: its price equals `current`, at most 2 units in total have that price, and the next price is at least 25% higher (`next × 4 ≥ current × 5`). `rows` is a flat list of unit price and units, in any order. Without a next price, or with an invalid or missing value, the result SHALL be `nil`.

#### Scenario: One cheap unit
- **WHEN** one unit is listed at 200 copper, 18 units at 1450 and the trend is 1400
- **THEN** the next price is 1450 with 1 bait unit, and the suggested price is 1400 copper

#### Scenario: Real supply
- **WHEN** three units are listed at 200 copper and 18 units at 1450
- **THEN** there is no bait

#### Scenario: Small step
- **WHEN** one unit is listed at 1000 copper and the next price is 1249
- **THEN** there is no bait; at 1250 there is

#### Scenario: Price moved
- **WHEN** the cheapest listed price is 200 copper and the current price is 300
- **THEN** there is no bait

### Requirement: Use of a bait
A Sell row with a bait SHALL use the next price as its current price for the projection and the suggestion, both still capped by the trend, and SHALL show both prices. Only a search of today SHALL count. SellThat SHALL check the latest search again before it stages the stack.

#### Scenario: Supply since the search
- **WHEN** a later search finds ten units at the price that was a bait
- **THEN** SellThat does not stage the stack at the old suggestion

#### Scenario: Older search
- **WHEN** the search is from yesterday
- **THEN** there is no bait and the lowest price counts

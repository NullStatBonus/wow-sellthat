# trade-history Specification

## Purpose
Preserve enough evidence to compare recommendations with the player's actual trading results.

## Requirements

### Requirement: Trading evidence
SellThat SHALL retain bounded original recommendations including item, strategy, quantity, acquisition price, competing listings, target, projected fees and profit. It SHALL link acted recommendations to purchases and postings by character and lot, including returns, reposts and final sales.

#### Scenario: Revised target
- **WHEN** the market changes after Find
- **THEN** the original recommendation keeps its target

### Requirement: Strategy results
SellThat SHALL track idle-filtered trading sessions and show strategy results, hourly earnings, sell-through, holding times and capital still held. Win rate counts fully sold purchases with known net results after prior deposit losses. Sell-through counts sold units over purchased units. Exclude ambiguous results.

#### Scenario: Returned listing
- **WHEN** an auction is cancelled, posted again and sold
- **THEN** the purchase has two postings, one sale and one lost deposit

### Requirement: Follow-up evidence
Existing live searches SHALL prioritize due observations at 1, 6, 24 and 48 hours. Retain actual timestamps. Missing observations remain unknown. Distinguish unbought signals and completed sales.

#### Scenario: Missed window
- **WHEN** the next search occurs after seven hours
- **THEN** it can supply the six-hour observation only

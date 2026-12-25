# trading-guardrails Specification

## Purpose
Prevent unreliable quotes and incomplete trading outcomes from implying a safe profit.

## Requirements

### Requirement: Reliable depth
SellThat SHALL discard conflicting depth and exclude partial and player-owned replies from follow-ups.
#### Scenario: More stock
- **WHEN** a browse total changes at the same price or a Find returns a different stack
- **THEN** the old depth no longer supports a purchase

### Requirement: Visible uncertainty
Finance SHALL distinguish attribution, missing inventory, missing costs, coverage, small samples and collection delay.
#### Scenario: Transfer
- **WHEN** purchased stock disappears without a confirmed sale
- **THEN** Finance flags the discrepancy without recording a sale

### Requirement: Foundation isolation
The foundation run SHALL exclude trading actions and automatic exports. CI SHALL run pinned client checks and fail timed-out mutants.
#### Scenario: Unreviewed macro
- **WHEN** an import includes an unapproved action
- **THEN** validation fails

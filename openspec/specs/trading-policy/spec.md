# trading-policy Specification

## Purpose
Detect unsafe trading regressions and changes that bypass foundation tests.

## Requirements

### Requirement: Trading holdouts
The policy gate SHALL reject bad depth, profit, attribution, follow-up and inventory results and missing evidence.
#### Scenario: Changed depth
- **WHEN** the cheap tier exceeds the plan limit
- **THEN** the policy rejects an executable pick

### Requirement: Foundation holdouts
The policy gate SHALL reject trading side effects in foundation mode and removal of required CI checks.
#### Scenario: Unreviewed action
- **WHEN** a trading macro enters the foundation plan
- **THEN** the gate fails

# embedded-presentation Specification

## Purpose
Keep report controls and diagnostics usable when other addons load different versions of the same libraries. Preserve player settings and live log access.

## Requirements

### Requirement: Embedded library inventory

Both clients SHALL load LibStub once before the pinned runtime and generated inventory. About and diagnostics SHALL compare each embedded minor with the active registry on every open or export.

#### Scenario: Another addon loads later

- **WHEN** a newer provider registers after About closes
- **THEN** reopening shows the new minor and newer status without assigning the embedded revision to the active library

#### Scenario: Missing provider

- **WHEN** a required method is absent
- **THEN** report incomplete support and keep unrelated settings and redacted log data available

### Requirement: Independent display and copy controls

The report SHALL preserve saved opacity, default new surfaces to the theme color at 100 percent opacity and permit locking and resetting position. A copy snapshot SHALL remain independent of the live log.

#### Scenario: The log changes

- **WHEN** a user copies the log and then refreshes or clears the live view
- **THEN** the copy remains unchanged and refresh preserves the reading position

#### Scenario: Surface hidden

- **WHEN** background opacity is zero
- **THEN** surface fills and edges disappear and text keeps its own opacity

### Requirement: Navigation follows the report host

The report SHALL keep page buttons above the active host when moving between the auction house and the standalone window.

#### Scenario: Move the shared report

- **WHEN** a player opens the auction tab and then moves the report into its own window
- **THEN** the navigation buttons accept input in both hosts and keep their level relative to the report

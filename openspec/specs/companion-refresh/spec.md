# companion-refresh Specification

## Purpose
How SellThat Companion refreshes prices without an open window, on the player's request and within the limits that protect data sources.

## Requirements

### Requirement: The player turns the refresh on
The background refresh SHALL be off until the player turns it on. The Companion SHALL allow this only when a data source plugin is chosen and allowed. Turning it on SHALL register one job for the current user with the computer's scheduler, without administrator rights. Turning it off SHALL remove the job.

#### Scenario: New installation or update
- **WHEN** a player installs or updates the Companion, also with the old auto-sync turned on
- **THEN** no job exists and the switch is off

#### Scenario: No data source
- **WHEN** no plugin is chosen and allowed
- **THEN** the switch cannot be turned on and the window says why

#### Scenario: Turn off
- **WHEN** the player turns the switch off
- **THEN** the job is removed and no refresh starts

#### Scenario: The scheduler refuses the job
- **WHEN** the computer does not accept the job, or has no supported scheduler
- **THEN** the switch stays off and the Companion shows the reason

### Requirement: Refresh without a window
The job SHALL check at most once every 10 minutes if a refresh is due, and SHALL end after that check or refresh. It SHALL work with the window closed, after a restart and after sleep, while the player is logged in. It SHALL open no window. It SHALL NOT wake a sleeping computer.

#### Scenario: Refresh is due
- **WHEN** the chosen time since the start of the last sync has passed
- **THEN** the next check syncs every saved market and ends

#### Scenario: Computer was asleep or off
- **WHEN** a refresh became due during that time
- **THEN** one refresh runs after a later check, not one for each missed time

#### Scenario: Not due
- **WHEN** a check finds that no refresh is due
- **THEN** it makes no web request and changes no price file

### Requirement: The refresh protects data sources
The background refresh SHALL follow every limit of the `companion-plugins` capability. The time between refreshes SHALL never be shorter than the plugin's shortest interval or a longer wait after failures or a busy source. A sync that the player starts SHALL count.

#### Scenario: Player synced shortly before
- **WHEN** the player started a sync within the chosen time
- **THEN** the job waits until that time has passed since that sync

#### Scenario: Source asks for a pause
- **WHEN** the source asked the Companion to wait longer than the chosen time
- **THEN** no check makes a request before that wait ends

#### Scenario: Plugin with new hosts
- **WHEN** the chosen plugin changed its web hosts
- **THEN** the job makes no request until the player allows them in the window

### Requirement: Visible state
The window and `refresh status` SHALL show if the refresh is on, the last good refresh, the next one and the last problem. A good refresh SHALL clear the problem. When the switch is on but no check ran for more than 30 minutes while the window was open, the window SHALL say that the computer does not run the job.

#### Scenario: Failed refresh
- **WHEN** a refresh fails
- **THEN** the old prices stay and the window shows the problem and the next refresh

#### Scenario: Job blocked by the computer
- **WHEN** the player or the system turned the job off in the computer's settings
- **THEN** the window says that the refresh does not run and where to allow it

### Requirement: The job follows the app
Opening the window SHALL repair a job that is missing or points to another place, when the switch is on. The Companion SHALL NOT register a job from a temporary place that the system gives to a downloaded app.

#### Scenario: App was moved
- **WHEN** the player moves the app and opens it
- **THEN** the job points to the new place

#### Scenario: App runs from a temporary place
- **WHEN** macOS runs a downloaded app from a temporary folder
- **THEN** the switch stays off and the window asks the player to move the app to Applications

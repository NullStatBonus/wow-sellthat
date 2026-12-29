# companion-data Specification

## Purpose
Where the Companion market data comes from, and how a sync and older files keep the player's prices safe.

## Requirements

### Requirement: A failed sync keeps the prices
The Companion SHALL NOT replace prices with nothing. When no synced market has items, or a market without items has items in the existing data file, it SHALL return an error that names what failed and says that the existing prices were kept, and SHALL leave the file unchanged with no temporary file. A market without items that has no items in the file SHALL NOT block the other markets.

#### Scenario: Every request fails
- **WHEN** no market returns an item
- **THEN** the data file stays unchanged

#### Scenario: One market fails
- **WHEN** one market returns no item and the file has prices for it
- **THEN** the error names that market and the data file stays unchanged

#### Scenario: New market with no items
- **WHEN** a market returns no item and the file has no prices for it
- **THEN** the other markets are written

### Requirement: Older files and settings load
The addon SHALL load a data file that lists sources or item fields the Companion no longer writes, and SHALL show the credits that the file names. The Companion SHALL load a saved config that has keys it no longer uses.

#### Scenario: Older data file
- **WHEN** a data file names a second source
- **THEN** the data loads without error

### Requirement: Market data comes from the chosen plugin
The Companion SHALL take market data only from the one plugin that the player chose. The public download SHALL contain no working data source. Data files SHALL keep their current format, source codes and market keys, and SHALL name the credit and the link of the plugin that supplied the data.

#### Scenario: No plugin
- **WHEN** a player starts a sync and no plugin is chosen
- **THEN** the sync fails, explains how to add a plugin and names the plugin spec
- **AND** it writes no file
- **AND** the finance export, the data file status and the reset calculator still work

#### Scenario: Data file from an earlier release
- **WHEN** the addon or an offline tool loads a data file that the built-in source wrote
- **THEN** the prices and their credit load as before

### Requirement: Classic Era has no Companion prices
The Companion SHALL NOT write data for a Classic Era market, and the addon SHALL NOT tell a Classic Era player to run the Companion for new prices.

#### Scenario: Classic Era market
- **WHEN** every selected market is Classic Era
- **THEN** the sync fails with an explanation and writes no file

### Requirement: A sync needs the AddOns folder
The Companion SHALL check before the first web request of every sync that the folder for `SellThat_Data` exists and that SellThat is installed there: `SellThat` next to it has `SellThat_Vanilla.toc` or `SellThat_Camelot.toc`. When one of them is missing, the sync SHALL fail with an explanation, SHALL make no request and SHALL create no folder. This failure SHALL NOT count as a sync.

#### Scenario: Game drive is not connected
- **WHEN** the drive with the game is not connected
- **THEN** the sync names the folder that it cannot find, makes no request and creates nothing

#### Scenario: Old files where the drive is mounted
- **WHEN** the drive is not connected and the empty mount folder still has an `AddOns` folder without SellThat
- **THEN** the sync says that SellThat is not installed there, makes no request and writes nothing

#### Scenario: Drive lost during a sync
- **WHEN** the folder or SellThat is gone when the sync wants to write
- **THEN** the sync says that the new prices were not written and creates no folder

#### Scenario: No permission
- **WHEN** the system does not let the Companion open the folder
- **THEN** the sync says that permission is missing, makes no request and creates nothing

#### Scenario: Drive is back
- **WHEN** the folder exists again
- **THEN** a sync can start at once if the wait of the data source has ended

### Requirement: One sync at a time
Only one sync SHALL run at a time on one computer for one user, from the window, the background refresh and the command line together. A second sync SHALL make no request. A crashed sync SHALL NOT block later ones.

#### Scenario: Refresh during a manual sync
- **WHEN** the background check runs while the player's sync is active
- **THEN** the check ends without a request

#### Scenario: Crash
- **WHEN** a sync ends by a crash
- **THEN** a later sync can start after the normal wait

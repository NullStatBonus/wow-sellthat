# companion-plugins Specification

## Purpose
How SellThat Companion loads and runs data source plugins safely, and the published contract that plugin authors build against.

## Requirements

### Requirement: Plugin folder and manifest
A plugin SHALL be a folder with `plugin.json` and `source.lua` that is the same on macOS, Windows and Linux. The manifest SHALL state the API version, ID, name, version, credit line, https link, game versions, web hosts and shortest sync interval. The Companion SHALL refuse a manifest that does not match the published schema, including one with an unknown field.

#### Scenario: Valid plugin
- **WHEN** the Companion reads a plugin that matches the spec
- **THEN** it shows the name, version, credit and web hosts without running a request

#### Scenario: Missing credit
- **WHEN** a manifest has no credit line or a blank one
- **THEN** the Companion refuses the plugin and names the field

#### Scenario: Other API version
- **WHEN** a manifest names an API version that the Companion does not support
- **THEN** the Companion refuses the plugin before it runs the script

### Requirement: Machine-readable plugin spec
The repository SHALL publish the plugin contract for each API version as a JSON Schema for the manifest, a JSON description of the functions, row fields, units, limits, sandbox and error codes, a Luau type file and a file of conformance cases. The Companion SHALL read its manifest rules and limits from these files, and its tests SHALL run every conformance case.

#### Scenario: Changed limit
- **WHEN** a limit changes in the published spec
- **THEN** the Companion uses the new limit without another code change

#### Scenario: Author without a connection
- **WHEN** an author runs a plugin with recorded replies
- **THEN** the Companion makes no web request
- **AND** it can report the result, or an error code from the spec, as JSON
- **AND** it writes no price file

### Requirement: Stable API versions and an example
A plugin for one API version SHALL keep working until that version number changes. The spec SHALL include an example plugin that cannot fetch real data and that passes the published checks.

#### Scenario: New optional field
- **WHEN** a Companion release adds an optional field to an API version
- **THEN** a plugin written before that release still runs without a change

#### Scenario: Example plugin
- **WHEN** an author runs the example with its recorded replies
- **THEN** it reports invented prices and makes no web request

### Requirement: Sandboxed plugin
A plugin SHALL run as Luau source text with no access to files, programs, environment, code loading or other libraries outside the published list. The Companion SHALL stop a script that passes its time, memory, request or row limit, and the script SHALL NOT be able to catch the time limit. Time spent waiting for a reply SHALL NOT count as script time.

#### Scenario: Endless loop
- **WHEN** a script loops forever, also inside a protected call or a built-in function
- **THEN** the Companion stops it with the time limit error and keeps the existing prices

#### Scenario: Too much memory
- **WHEN** a script passes the memory limit
- **THEN** the Companion stops it, stays open and keeps the existing prices

### Requirement: Limited web access
A plugin SHALL reach the web only through the Companion, with https GET requests to the exact hosts in its manifest, on the default port and without a login. The same rule SHALL apply to every redirect. Each request SHALL keep the published limits for size and time.

#### Scenario: Host that is not listed
- **WHEN** a script asks for another host, a subdomain, an IP address, another port or http
- **THEN** the Companion blocks the request before it connects

#### Scenario: Redirect
- **WHEN** a listed host redirects to a host that is not listed
- **THEN** the Companion does not follow it and reports a blocked host

#### Scenario: Reply that is too large
- **WHEN** a reply passes the size limit
- **THEN** the Companion stops reading it and the request fails

### Requirement: The Companion decides the price
A plugin SHALL send raw rows: item, time, lowest price, market value, median, quantity and sold per day. The Companion SHALL use the lower of lowest price and market value, and the median only when both are missing. It SHALL skip and count a row with a wrong type or a value out of range. It SHALL never treat a missing value as 0. For repeated rows of one item and day it SHALL keep the lowest price.

#### Scenario: Bad rows
- **WHEN** a plugin sends good rows and rows with a wrong type
- **THEN** the good rows are used and the sync reports how many rows were skipped

#### Scenario: Only bad rows
- **WHEN** no row is usable
- **THEN** the sync fails and the existing prices stay

### Requirement: The player chooses the source
The Companion SHALL NOT run a new plugin before the player chose it after seeing its name, credit and web hosts. One plugin SHALL be active at a time. When the web hosts of the chosen plugin change, the Companion SHALL ask again before it runs.

#### Scenario: New plugin folder
- **WHEN** a player adds a plugin folder
- **THEN** the Companion lists the plugin and makes no request until the player chooses it

#### Scenario: Changed hosts
- **WHEN** a plugin update adds a web host
- **THEN** the next sync stops, shows the hosts and asks the player to choose the plugin again

### Requirement: Care for data providers
A plugin SHALL NOT be able to go online without the Companion's protection of the data provider. In one sync the Companion SHALL send one request at a time, keep the connection open between requests, and keep the published pause and the published total of requests, with redirects included. It SHALL NOT try a request again, and it SHALL request the same address once for all markets. Each request SHALL name the Companion and its version and accept compression.

#### Scenario: Several markets
- **WHEN** one sync reads several markets that need the same address
- **THEN** the Companion requests that address once and uses one connection for each host

#### Scenario: Source asks for a pause
- **WHEN** the source answers 429 or 503
- **THEN** the Companion sends no further request in that sync, also when the script catches the error
- **AND** the next sync waits at least for the time in `Retry-After`, up to the published maximum

#### Scenario: Repeated failures
- **WHEN** syncs that reach the source fail in a row
- **THEN** each further failure doubles the wait, up to the published maximum, and a good sync ends it

#### Scenario: Unchanged reply
- **WHEN** the source sent an `ETag` or `Last-Modified` header and its data did not change
- **THEN** the next sync does not download the reply again

### Requirement: Shortest sync interval
The Companion SHALL keep the interval for each web host, so that a copied or renamed plugin does not shorten it. It SHALL wait at least the plugin's shortest interval between the starts of two syncs, for scheduled syncs and for a sync that the player starts. A failed sync SHALL count. An analysis command that reads live prices SHALL count as a sync. One sync MAY cover several markets.

#### Scenario: Sync again too soon
- **WHEN** a player starts a sync before the interval ends
- **THEN** the Companion makes no request and shows when the next sync is possible

#### Scenario: Clock moved back
- **WHEN** the last sync time is in the future
- **THEN** the Companion does not wait longer than one interval

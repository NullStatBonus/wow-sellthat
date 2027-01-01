# shared-controls Specification

## Purpose

Keep SellThat navigation, financial details and merchant controls consistent across both supported clients.

## Requirements

### Requirement: Shared presentation
SellThat SHALL embed verified LibThatThat minor 21 and use compatible active widgets without delegating pricing, persistence or transactions.

#### Scenario: Selectable live history
- **WHEN** the active provider supports the shared history control
- **THEN** use one selectable history view inside the existing Log scroll area and keep the selection when text has not changed
- **AND** redact sensitive and unknown payloads before display and filtering, preserve the saved history and keep each copy preview frozen

#### Scenario: Compact scan progress
- **WHEN** a scan or refresh is running on a provider with the shared progress control
- **THEN** update the existing header or active full scan row without rebuilding the item list
- **AND** show only the count or status for an unknown total or zero background opacity and clear progress on cancellation, failure or completion

#### Scenario: Shared command feedback
- **WHEN** the player changes background opacity, resizes a command or reuses a row
- **THEN** preserve the shared focus, selection and disabled states and apply opacity only through supported channels
- **AND** explain a blocked transaction, keep the last quote separate from current prices and recheck authority before dispatch

#### Scenario: Deliberate navigation
- **WHEN** the player tabs out of a Log editor with an active shared window that supports footer focus
- **THEN** allow arrow navigation over available actions, one activation per Enter or Space and Escape to release focus before closing
- **AND** prevent covered actions while editing, during combat and behind a foreground window

#### Scenario: Shared actions and copies
- **WHEN** the active library supports shared buttons and copy windows
- **THEN** use the default Raised Steel presentation and the shared copy window for each diagnostic scope
- **AND** let the shared footer wrap all five log actions and retain the filter, scroll and history when a preview closes
- **AND** use the current provider on the next copy request after a library upgrade

#### Scenario: Previous or incomplete embed
- **WHEN** an active constructor or required controller is missing
- **THEN** explain the missing presentation locally, retain the current draft and recover only on request without a second renderer

#### Scenario: Integration settings
- **WHEN** the player opens Advanced or returns there from an integration page
- **THEN** show neither the KeepThat nor the CheckThat switch and preserve both settings
- **AND** show each switch on its own page under Integrations

#### Scenario: Profile settings
- **WHEN** the player edits a price
- **THEN** validate all three denominations together, commit once and support Undo without changing other fields

#### Scenario: Finance overview
- **WHEN** the player opens Finance
- **THEN** keep the main navigation visible, show one row of Both, Vendors and Auction House cards, and show scope, period, net, receipts, payments and a daily chart
- **AND** replace the overview with in-place detail and restore its filters and scroll position on Back
- **AND** preserve both sources by default in standalone and Auction House in the auction host

#### Scenario: Merchant safety
- **WHEN** a row scrolls or its chart refreshes
- **THEN** retain selection and never dispatch a sale on refresh

#### Scenario: Confirmation failure
- **WHEN** a merchant confirmation throws, is rejected or refers to an earlier visit
- **THEN** cancel the exact request, keep ordinary Sell All clicks separate from approval and dispatch no item
- **AND** require a new review before dispatching the newly approved batch once

#### Scenario: Opening the merchant companion
- **WHEN** the opening checks and any automatic sales finish
- **THEN** start on Junk with auto-sell off, even if the tab is empty
- **AND** with auto-sell on, show Sold for a confirmed automatic sale if the ledger is enabled
- **AND** otherwise select the first enabled tab in the order Profitable, Held, Sold
- **AND** keep an enabled manual selection during refreshes and companion reopens until the merchant visit ends

#### Scenario: Changing library winner
- **WHEN** another provider loads before or after SellThat
- **THEN** report current availability and active versions separately from the packaged revisions and hashes

#### Scenario: Settings failure
- **WHEN** one page fails on open, selection, refresh or resize
- **THEN** preserve the shell, navigation and Close, report the failure and retry only on request

#### Scenario: Profile scope
- **WHEN** a player opens Profiles through Settings, the compact picker, keyboard or a slash command
- **THEN** use the unchanged six-row LibThatThat Profiles page bound to the native store
- **AND** if the page is unavailable, explain why and leave other pages usable without an Ace profile dialog

#### Scenario: Profile changes
- **WHEN** the player requests Switch, Reset, Copy or Delete
- **THEN** let the shared page ask once and recheck the current store, character, active key and eligibility before one operation
- **AND** cancellation, navigation, stale targets and unavailable data cause no writes
- **AND** protect shared, active, personal and assigned keys from deletion
- **AND** when the active settings change, discard stale drafts, confirmations and Undo, preserving account history and ledgers

#### Scenario: New and Save As
- **WHEN** the player chooses a fresh name on Profiles or uses Save current as profile on Advanced
- **THEN** New activates Starter defaults and Save As activates a copy of current settings
- **AND** reject invalid and duplicate names without replacing any settings

#### Scenario: Diagnostics
- **WHEN** the player reviews local history
- **THEN** retain the newest 200 strings across login, prefix new entries with time, addon, severity and area, and copy only the selected scope
- **AND** require current confirmation before clearing only diagnostic history

#### Scenario: Local replies
- **WHEN** a command or observed sale produces a message
- **THEN** dispatch one locally formatted line with a single addon title and preserve valid item links and exact coin units

#### Scenario: Current protection
- **WHEN** the player asks to stage an item after a sweep
- **THEN** recheck the displayed stack, current price, profile and active protection before handing it to the auction UI
- **AND** suppress sale advice and staging on a protected or unknown answer from the required provider
- **AND** preserve standalone use and explicit opt-out for auction advice

#### Scenario: Display amounts
- **WHEN** a player reviews a price, threshold, receipt or total
- **THEN** identify gold, silver and copper with native coin icons, retain the projection policy and show exact realized amounts
- **AND** keep editable command syntax and diagnostic exports plain

#### Scenario: Shared report and merchant controls

- **WHEN** the player filters and sorts picks, resizes a report or returns from a drawer
- **THEN** preserve the item identity and keep the report usable in both hosts
- **AND** fit the merchant companion to its host with scrolling rows and fixed actions

#### Scenario: Independent channel comparison

- **WHEN** a daily observation is selected
- **THEN** chart and table SHALL share the selected date and exact signed amount
- **AND** keep unknown values distinct from measured zero

### Requirement: Log history height
SellThat SHALL give the history control the remaining viewport height below search on each render.

#### Scenario: Short and long logs
- **WHEN** the player opens, filters or resizes the Log
- **THEN** short history fills the available space on providers that accept a height
- **AND** long history scrolls in the existing window on all supported providers

### Requirement: Stable report and settings layout
SellThat SHALL preserve host routes and actions while requesting compact shared controls.

#### Scenario: Report destinations
- **WHEN** a player navigates or queue counts change
- **THEN** keep each destination in order, show the selection and give each summary one line on providers with navigation mode
- **AND** retain the page selector on narrow reports

#### Scenario: Settings and diagnostics
- **WHEN** a player opens a settings page
- **THEN** show the page title and each introductory description once and request compact number and choice controls
- **AND** keep About free of action buttons and provide log access through `/st log`
- **AND** request compact footer actions for history and copy previews

### Requirement: Shared settings header
SellThat SHALL show the addon name above a localized active profile label on the shared settings window.

#### Scenario: Active profile changes
- **WHEN** the settings window opens or refreshes after a profile switch
- **THEN** the title is SellThat and the English subtitle reads `Profile: <active name>`
- **AND** profile names are literal and their stored values are unchanged

### Requirement: Safe settings changes and accurate integration status
SellThat SHALL apply compatible price-day limits and confirm account-wide restoration through LibThatThat. Integration pages SHALL describe the current provider state and sale restrictions.

#### Scenario: A strategy needs a longer lookback
- **WHEN** a player chooses a strategy needing more price days than the lookback
- **THEN** show the required change before saving and apply both together only after approval
- **AND** Undo restores the old strategy, budget and lookback
- **AND** manual edits, slash commands and Undo cannot save an impossible pair
- **AND** loading an older incompatible profile extends the lookback to its required days

#### Scenario: Restore every ignored item
- **WHEN** a player selects Restore all
- **THEN** confirm the account-wide count and reject a changed list, page or profile
- **AND** cancellation preserves the list, single restores remain immediate and no sale starts

#### Scenario: Integration availability
- **WHEN** a player checks the integration index and detail pages
- **THEN** stale outside data shows its age and the same refresh instructions as chat
- **AND** CheckThat reporting requires a working provider
- **AND** KeepThat opt-out explains that auctions bypass KeepThat and merchants hold uncleared items while KeepThat is loaded
- **AND** the merchant list identifies the opt-out on affected rows

#### Scenario: A wide host window
- **WHEN** the player views Finance or the Junk protection disclosure
- **THEN** bound the scope, period and disclosure widths to 176, 156 and 220 respectively within available space

#### Scenario: Only readable integrations
- **WHEN** a player opens Settings or types `/st settings <page>`
- **THEN** Integrations lists only Auctionator, KeepThat, CheckThat and Outside price data
- **AND** an unknown page name opens Home without an error

### Requirement: Consistent settings and window actions
SellThat SHALL use the shared Close button for addon windows, explain Settings sections, and present Enable debug recording, Show debug report and Clear recording in order. Merchant lists SHALL open Held when Profitable is empty and omit unavailable Junk. Tables SHALL distinguish adjacent rows and keep selection visible.

#### Scenario: Review the controls
- **WHEN** a player opens Advanced and inspects Debug
- **THEN** the recording toggle precedes report and clear actions
- **AND** closing Settings leaves the selected profile intact

### Requirement: Settings diagnostics and command reference
SellThat SHALL present Recording, Debug report and Clear with separate instructions. About SHALL show version, purpose, a getting started tip and library status in one column. CLI SHALL list chat commands separately.

#### Scenario: Inspect loaded versions
- **WHEN** a player opens About with the bundled provider
- **THEN** each library shows embedded and active versions and status without a separate expansion action
- **AND** choosing CLI and returning to About retains the active profile

### Requirement: Opaque Settings background
The Settings window SHALL use the color of the active theme at full opacity, independently of the player's window color and opacity.

#### Scenario: Refresh Settings
- **WHEN** a player opens Settings or changes pages
- **THEN** the window background keeps the theme color at full opacity and other windows retain their configured appearance.

### Requirement: Themes
A new player, a new profile and a reset profile SHALL start with the Classic theme at 100 percent background, text and icon opacity and size. Settings > Appearance SHALL offer Classic, the built-in LibThatThat themes and Black and save the choice in the profile. A window color that the player picked SHALL win over the theme, and one action SHALL return to the theme color. Text, fills and edges that SellThat paints SHALL use the colors of the active theme, with a contrast of at least 4.5 between text and the row color. Chart lines and item quality keep their own colors. Every amount SHALL keep its sign.

#### Scenario: Choose a theme with open windows
- **WHEN** the player chooses a theme, undoes the choice or changes the profile
- **THEN** open windows change color without a reload

#### Scenario: Old profile with the black default
- **WHEN** a profile from before 1.0.2 has pure black as its window color
- **THEN** it follows the theme once, and black that the player picks later stays

#### Scenario: Unknown saved theme
- **WHEN** the saved theme does not exist
- **THEN** SellThat shows Classic and keeps the saved choice

#### Scenario: Profile from before 1.1.0
- **WHEN** a profile from an older version has no saved opacity
- **THEN** it keeps the old default, 80 percent background, after the update, a reload and a profile switch

### Requirement: Settings layout
Every settings page SHALL be built from LibThatThat form rows, which set all edges, widths and gaps. Every page SHALL have one help line of at most 100 characters under its title. An on or off setting SHALL be a check box. A short number range SHALL have a slider and a number box, and neither SHALL refuse a value that was allowed before.

#### Scenario: Slider drag
- **WHEN** the player drags a slider
- **THEN** each step is saved, the reports are computed once when the player lets go, and one Undo restores the value from before the drag

#### Scenario: Move the report window
- **WHEN** the player selects Move and then Cancel, opens another page, locks the position or changes the profile
- **THEN** the saved position stays the same

### Requirement: Theme tab
Settings > Appearance SHALL show the Theme tab of LibThatThat, then a Report window tab with the sample, lock, move and reset position. The check boxes for the minimap button, bag marks and tooltip line SHALL be on Home. The tab owns theme, size, window color and the background, text and icon opacity, and no other row SHALL change the same value. The look SHALL be saved in the profile. A profile with the standard look SHALL follow the shared theme of all compatible addons after the player sets one. A profile with its own theme or look SHALL keep it until the player changes the look of all compatible addons. With a LibThatThat that has no Theme tab, SellThat SHALL show its old controls and use its old values.

#### Scenario: Existing profile
- **WHEN** a profile with a changed theme, size, color or opacity opens for the first time
- **THEN** SellThat moves the values once, keeps the old values in the profile and looks the same after a reload and a profile switch

#### Scenario: Reset look
- **WHEN** the player selects the default look
- **THEN** the old values do not return after a reload

#### Scenario: Old commands
- **WHEN** the player reads or sets `bgalpha`, `textalpha` or `iconalpha`
- **THEN** the names, limits and percent units are the same as before

#### Scenario: Another addon changes the shared look
- **WHEN** another addon that shares its look changes it and SellThat has its own look
- **THEN** SellThat does not change

### Requirement: Window controls
Every SellThat window SHALL use the title bar controls and glyphs of LibThatThat: Close at the right edge, then Settings where the window opens it. The auction house tab SHALL show the same Settings glyph at its top right. With a LibThatThat that has no shared glyphs, each window SHALL still have Close, and the report and vendor windows SHALL still open Settings.

#### Scenario: Older library from another addon
- **WHEN** another addon loads a LibThatThat without shared glyphs first
- **THEN** every window opens and SellThat shows its own Settings icon

#### Scenario: Look change during a sale
- **WHEN** the look changes while a merchant sale runs
- **THEN** SellThat repaints its windows and the sale continues

### Requirement: True status reply
`/st status` SHALL give a next step that helps: no full scan request when prices are from today, a held merchant sales notice for vendors only when a loaded KeepThat cannot answer, and a missing Auctionator notice when it is not active.

#### Scenario: Prices from today
- **WHEN** a full scan ran today
- **THEN** the reply does not ask for a full scan

### Requirement: Common commands and debug report
Commands, replies, the debug report and questions SHALL follow the commands standard of LibThatThat. `/st help` SHALL print the rows of the CLI tab. `/st log clear` SHALL ask before it clears, also when the recording is empty. Clearing SHALL remove only the recording. A wrong value SHALL get one line that names the values that fit.

#### Scenario: Clear an empty recording
- **WHEN** the player runs `/st log clear` and the recording has no events
- **THEN** ask "Clear the recording?" and say nothing after Cancel

#### Scenario: Unknown Settings page
- **WHEN** the player runs `/st settings` with a page that does not exist
- **THEN** reply "Unknown page. Pages:" and the page ids, and open nothing

### Requirement: Windows follow the look
Settings, the log, its copy window and every question SHALL use the theme, window color, opacity and size of the profile, the same as the report. When the text opacity is below 20 percent, these windows SHALL leave out opacity and size, so the player can read them.

#### Scenario: New opacity
- **WHEN** the player changes the opacity on the Theme tab
- **THEN** the open SellThat windows use it at once

### Requirement: Settings item summary names a missing price source
When no price source is active, the Settings item summary SHALL say that Auctionator is missing and SHALL NOT ask for a full scan.

#### Scenario: Auctionator is missing
- **WHEN** neither Auctionator nor Companion data is active
- **THEN** the summary says that SellThat cannot find Auctionator

### Requirement: Popup color
Every menu, copy window and question SHALL use the player's window color, or the theme color without one, like the window that opens it. Opening the report for the first time during combat SHALL call no protected function.

#### Scenario: Default color
- **WHEN** the player has not changed the window color
- **THEN** every SellThat menu and confirmation has the theme color

#### Scenario: Player color
- **WHEN** the player chooses another window color
- **THEN** the menus and questions of the report, the log, the merchant window and Settings use that color

#### Scenario: First opening in combat
- **WHEN** the player opens the report for the first time during combat
- **THEN** the report opens and no protected keyboard function is called

### Requirement: Shared notices
SellThat SHALL show two messages as LibThatThat notices: a bought flip that arrived in the bags, and listings that changed before a purchase. All other messages SHALL stay in chat. When the library has no shared notices, refuses a notice or fails, the message SHALL show in chat. A muted notice SHALL NOT show in chat. Appearance SHALL have a Notices tab after Theme. The notice settings SHALL follow the active profile through a switch, copy, reset and deletion.

#### Scenario: Flip arrives
- **WHEN** a bought flip is in the bags
- **THEN** one notice names the item and says to open the auction house

#### Scenario: Older library
- **WHEN** the active library has no shared notices
- **THEN** the whole message shows in chat and Appearance has no Notices tab

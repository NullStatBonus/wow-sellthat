## ADDED Requirements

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

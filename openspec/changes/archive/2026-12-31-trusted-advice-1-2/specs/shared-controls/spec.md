## ADDED Requirements

### Requirement: Shared notices
SellThat SHALL show two messages as LibThatThat notices: a bought flip that arrived in the bags, and listings that changed before a purchase. All other messages SHALL stay in chat. When the library has no shared notices, refuses a notice or fails, the message SHALL show in chat. A muted notice SHALL NOT show in chat. Appearance SHALL have a Notices tab after Theme. The notice settings SHALL follow the active profile through a switch, copy, reset and deletion.

#### Scenario: Flip arrives
- **WHEN** a bought flip is in the bags
- **THEN** one notice names the item and says to open the auction house

#### Scenario: Older library
- **WHEN** the active library has no shared notices
- **THEN** the whole message shows in chat and Appearance has no Notices tab

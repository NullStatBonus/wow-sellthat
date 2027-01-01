## ADDED Requirements

### Requirement: Merchant for Self-Found characters
For a Self-Found character, auction prices, demand and market activity SHALL NOT hold or release a stack. Every other hold and protection SHALL stay. A stack that is not Junk SHALL stay in Held with the reason Not junk.

#### Scenario: Junk with an auction value
- **WHEN** a gray stack has a sustained auction value and the character is Self-Found
- **THEN** it is Junk and can sell

#### Scenario: Protected stack
- **WHEN** KeepThat protects a gray stack of a Self-Found character
- **THEN** the stack stays in Held

### Requirement: Bait at the merchant
The merchant review and the sold comparison SHALL use the next price when today's search shows a bait listing (profit-rules, Bait listing).

#### Scenario: Auction pays more than the bait
- **WHEN** one unit is listed under the vendor price and the next price pays more than the vendor after fees
- **THEN** the stack stays in Held

### Requirement: The game's own Sell All Junk
While the game asks to confirm its own Sell All Junk, SellThat SHALL warn with the number of gray stacks with a vendor price that it holds. It SHALL count bound stacks and stacks whose data has not loaded, and SHALL leave out bags that the player excluded from that button. The warning SHALL show in the merchant window, or in chat when that window is not open. It SHALL end with that question. SellThat SHALL NOT press the button, answer the question or hide it.

#### Scenario: Held gray stack
- **WHEN** KeepThat protects one gray stack and the game asks to sell all junk
- **THEN** SellThat says that the game will sell 1 held stack and that Cancel keeps it

#### Scenario: Nothing held
- **WHEN** SellThat holds no gray stack
- **THEN** there is no warning

#### Scenario: Question closed
- **WHEN** the question closes or another question takes its place
- **THEN** the warning ends

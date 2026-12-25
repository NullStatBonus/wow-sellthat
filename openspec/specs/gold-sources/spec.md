# gold-sources Specification

## Purpose

Define how SellThat records balance changes and assigns each change to a source.

## Requirements

### Requirement: Realized gold comes only from GetMoney
Realized gold SHALL be computed only from changes of the character's money as the game reports it (`GetMoney`), as the difference of two balances in integer copper. Each change SHALL be recorded once. SellThat SHALL NOT estimate realized gold from prices, projections or item values.

#### Scenario: One money event
- **WHEN** the balance changes from 5000 to 7500 copper once
- **THEN** one change of +2500 copper is recorded and no other record of it exists

#### Scenario: Same change seen twice
- **WHEN** two handlers read the same balance change
- **THEN** it is recorded once

### Requirement: Sources sum to the day's change
For each character and day, the sum of received minus paid over all sources, plus the unobserved gap of that day, SHALL equal the closing balance minus the opening balance exactly. A change that the recorded parts do not explain SHALL be added to Other (unknown), never dropped.

#### Scenario: Day adds up
- **WHEN** a day has a quest reward of +1000, a vendor purchase of -300 and an unexplained -50
- **THEN** quest rewards received is 1000, vendor purchases paid is 300, Other paid is 50, and the net is 650 which equals closing minus opening

### Requirement: Gaps and first records are not income
A balance read with no money event that differs from the last known balance SHALL be recorded as an unobserved gap, never as a source and never as income. The first balance read of a character SHALL start its coverage and SHALL NOT be income.

#### Scenario: Offline change
- **WHEN** the player logs in with 900 copper more than the last known balance and no money event explains it
- **THEN** 900 is recorded as the day's gap and no source receives it

#### Scenario: First record
- **WHEN** a character is read for the first time with 12000 copper
- **THEN** no income is recorded and coverage starts that day

#### Scenario: No read at logout
- **WHEN** the player logs out and the client answers GetMoney with 0 during PLAYER_LOGOUT
- **THEN** nothing is recorded, and the next login compares against the balance recorded by the last money event

### Requirement: Source list
Each change SHALL belong to exactly one of these sources, in display order: quest rewards, auction house sales, auction house purchases, AH deposits and cuts, vendor sales, vendor purchases, loot, mail and trade, repairs, flight and training, other (unknown). On hand SHALL be the measured purse balance, not a source. AH deposits and cuts SHALL treat the deposit paid and the cut as paid and a returned deposit as received.

#### Scenario: Seller invoice parts
- **WHEN** a seller invoice gives a sale of 100000, a cut of 5000 and a returned deposit of 2000, and the money taken is 97000
- **THEN** sales receive 100000, AH deposits and cuts pay 5000 and receive 2000

### Requirement: Attribution from a visible context only
A source SHALL require one visible context. Valid contexts are an open merchant, mailbox, trade, loot window, auction house, flight master or trainer, a recent repair, post, purchase, invoice collection or quest turn-in, or confirmed delayed loot. With zero or multiple contexts the whole change SHALL go to Other. The amount SHALL NOT select a source. Evidence SHALL explain at most one change.

#### Scenario: Merchant sale
- **WHEN** money increases while a merchant is the only context
- **THEN** the change is vendor sales received

#### Scenario: Repair
- **WHEN** money decreases at a merchant within the repair window after the player asked for a repair
- **THEN** the change is repairs paid

#### Scenario: Quest turn-in
- **WHEN** money increases within the quest window after a quest turn-in and no other context is open
- **THEN** the change is quest rewards received

#### Scenario: Overlap
- **WHEN** a quest turn-in and an open merchant both apply to one change
- **THEN** the change is Other (unknown)

#### Scenario: No context
- **WHEN** money changes with no window open and no recent action
- **THEN** the change is Other (unknown)

#### Scenario: Money in at the auction house
- **WHEN** money increases while the auction house is the only context and no invoice is taken
- **THEN** the change is Other (unknown)

#### Scenario: Evidence used once
- **WHEN** one repair action is followed by two money decreases inside the window
- **THEN** only the first is repairs and the second is attributed without that evidence

### Requirement: Timing windows are named parameters
SellThat SHALL use named windows. `WINDOW` is 10 s after repair, posting, purchase or invoice collection. `QUEST_WINDOW` is 1 s after `QUEST_TURNED_IN`. `LOOT_WINDOW` is 0.25 s from the first close. Duplicate closes SHALL NOT extend it. The notification and gain can arrive in either order after close. All values are provisional pending both clients in `plans/sellthat.probes.yaml`. Read open windows at the money event.

#### Scenario: Late notification
- **WHEN** a close is repeated after 100 ms and a notification arrives 300 ms after the first close
- **THEN** the notification cannot relabel a gain from the first close

#### Scenario: Inside the window
- **WHEN** a repair action is 9 s old when money decreases at a merchant
- **THEN** the change is repairs paid

#### Scenario: Outside the window
- **WHEN** a repair action is 11 s old when money decreases at a merchant
- **THEN** the change is vendor purchases paid

#### Scenario: Quest window
- **WHEN** a quest turn-in is 2 s old when money increases and no window is open
- **THEN** the change is Other (unknown)

### Requirement: Confirmed delayed loot
For a delayed loot payment the game SHALL report both `LOOT_CLOSED` and `CHAT_MSG_MONEY` within the loot window. Only the first nonzero balance change after close can qualify. It MUST be a gain with no competing context. A new loot session or login clears pending evidence. Chat contents SHALL NOT be read. A notification after the gain can only relabel the latest eligible Other event and its original daily totals. The balance and event count SHALL stay unchanged.

#### Scenario: Automatic loot
- **WHEN** loot closes twice, the game signals money loot and the purse increases 114 ms after the first close
- **THEN** that gain is loot once and the next gain needs its own evidence

#### Scenario: Notification after payment
- **WHEN** a gain arrives 144 ms after loot closes and the money-loot notification follows inside the window
- **THEN** the single gain moves from Other to Loot without a second receipt

#### Scenario: Unconfirmed payment
- **WHEN** a gain follows a loot close without a money-loot notification
- **THEN** the close alone does not identify the source

### Requirement: AH sales and purchases match the ledger
Auction house sales SHALL come from a collected seller invoice. Sale, cut and returned deposit SHALL be recorded only when sale plus deposit minus cut equals the money change exactly; otherwise the whole change SHALL be Other (unknown). Each invoice SHALL be counted once, so the totals match the flip ledger built from the same invoices.

#### Scenario: Invoice reconciles
- **WHEN** a seller invoice is taken at the mailbox and its parts equal the money change
- **THEN** the sale, the cut and the returned deposit are recorded as separate parts

#### Scenario: Invoice does not reconcile
- **WHEN** the invoice parts differ from the money change by any amount
- **THEN** the whole change is Other (unknown)

### Requirement: AH purchases and deposits
Auction house purchases SHALL be recorded from the gold drop at the moment of the buy action by the player, and that record is final. A buyer invoice only confirms identity and basis: it SHALL NOT create, change or remove a money record, and SHALL NOT charge the purse a second time. The deposit paid when posting SHALL fall on the day paid.

#### Scenario: Buyer invoice
- **WHEN** a buyer invoice arrives for an auction already paid for at the auction house
- **THEN** no further purse change is recorded for that purchase

#### Scenario: Purchase final at the drop
- **WHEN** the player buys at the auction house and the balance falls by 15000 copper, and the buyer invoice is taken later
- **THEN** auction house purchases paid is 15000 from the drop, the invoice adds no money event, and the day's sources still equal the purse change

### Requirement: Daily compaction
Raw events (time, source, signed copper) SHALL be kept for 7 days. After 7 days only the daily totals per source (received, paid) SHALL remain. Days older than 365 days SHALL be dropped. Compaction SHALL NOT change any daily total or any day's identity of sources to purse change. Compaction SHALL run at login and at the day rollover, and SHALL cost the stored raw events only.

#### Scenario: Old event compacted
- **WHEN** a raw event is 8 days old
- **THEN** the event is removed and its amount stays in that day's totals

#### Scenario: Totals unchanged
- **WHEN** compaction runs
- **THEN** every day's per-source received and paid are the same as before

### Requirement: Per-character coverage and realm totals
Records SHALL be keyed per character as Name-Realm. A realm total SHALL sum recorded characters of that realm only. For a realm day, each included character SHALL use its latest known balance on or before that date, marked Last known when carried. A character with no record SHALL be missing, never 0.

#### Scenario: Realm total
- **WHEN** two characters on a realm have records and a third has none
- **THEN** the realm total covers the two, the third is not listed, and no 0 is shown for it

#### Scenario: Carried balance
- **WHEN** a character was last observed three days before the selected date
- **THEN** its balance is used, marked Last known, with its last observed date

### Requirement: Coverage dates
Source totals SHALL show their coverage dates. For dates before tracking started they SHALL be unknown, not zero. Zero SHALL be used only for covered periods with confirmed zero movement.

#### Scenario: Before tracking
- **WHEN** the selected range starts before a character's first record
- **THEN** the source totals say source records start on the first record date and no zero is shown for earlier days

#### Scenario: Transfer between characters
- **WHEN** one tracked character mails gold to another with equal amounts
- **THEN** each side is recorded on its own character and day, and no match is inferred from the amounts

### Requirement: Unrecorded change line
The finance view SHALL show the change the game made while SellThat did not watch (offline, addon off, another computer, a day with no scan) as its own line named "Unrecorded change",, in Received when positive and in Paid when negative, included in the Total line. Sources plus Unrecorded change SHALL equal the closing minus the opening balance exactly. The line SHALL be shown only when not zero and SHALL NOT count as income or a flip result.

#### Scenario: Gold lost while the addon was off
- **WHEN** a day has a quest reward of +500 and the next login finds 200 copper less than the last known balance
- **THEN** an "Unrecorded change" line shows 200 paid and net -200, the Total line includes it, and sources plus the line equal the purse change

#### Scenario: No gap
- **WHEN** every change of the range was seen
- **THEN** no "Unrecorded change" line is shown

### Requirement: Charts break at gaps
The gold graph, the per-source chart and the price sparklines SHALL NOT draw a line, bar or area across a missing day. A series SHALL be split into runs of consecutive recorded days, and a segment SHALL join two points only when no day is missing between them, also after downsampling. A carried "last known" value SHALL NOT be drawn as a data point.

#### Scenario: Gap in the gold graph
- **WHEN** balances are recorded on days 1 to 3 and 6 to 7
- **THEN** segments join 1-2, 2-3 and 6-7 only

#### Scenario: Gap in a source chart or sparkline
- **WHEN** a source's days or a price's observations skip two days
- **THEN** no line joins the days either side

#### Scenario: Downsampling keeps the gap
- **WHEN** a long series with 31 missing days is reduced to at most 120 points
- **THEN** no segment crosses the missing days

### Requirement: Gap markers
Each gap in a chart SHALL be marked by a dimmed vertical marker between the two points it separates. The marker SHALL not be drawn when the chart opacity is zero. Where the chart has hover, the marker SHALL show the localized tooltip "No data from <date> to <date>" naming the first and last missing day.

#### Scenario: Marker and tooltip
- **WHEN** balances are recorded on days 1 to 3 and 6 to 7
- **THEN** one marker sits between days 3 and 6 and its tooltip reads "No data from <day 4> to <day 5>"

#### Scenario: Full series
- **WHEN** every day of the series is recorded
- **THEN** no gap marker is drawn

#### Scenario: Zero opacity
- **WHEN** the chart opacity is zero
- **THEN** no marker is drawn

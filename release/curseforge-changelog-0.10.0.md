# Forever Quest Navigator 0.10.0

FQN gets real pages instead of text boxes, leads you to quest givers, attunement steps and the nearest innkeeper, and watches your back in a fight.

## Pages in the main window

- **Pages instead of text boxes:** forecast, tonight, split times, trend, week, attunements, guides, reputation, characters, journal and the other reports open as pages with tiles, sections and clickable rows. "Copy as text" is still there.
- **Today:** one page with level, rested XP, streak, the next goal, the forecast, the check before a flight, attunements and leftovers; every row opens its page.
- **New groups:** Progress (Today, Forecast, Tonight, Splits, Trend, Week), Goals (Attunements, Class, Dungeons, Where is, Guide, Reputation) and Story (Journal, Chapters, Records, Characters, Guild race).
- **Back and forward** like a browser; `/fqn tools` opens the page you had open last, also after `/reload`.

## Leading you there

- **Where is ...? (`/fqn nearest`):** the arrow to the nearest innkeeper, flight master, mailbox, repair, bank, auction house, class trainer, weapon master, stable master, spirit healer or meeting stone of your faction (Questie's town data).
- **Attunements (`/fqn attune`):** every chain step; a click leads to the quest giver (for dungeon givers: the entrance), a quest in the log is selected.
- **Class quests and dungeon quests:** pages that lead to the givers, with the dungeon entrance and "post to group".
- **Guides:** follow the route of your fastest character or import a text guide; every step is clickable.
- **`/way` without TomTom** and a TomTom stand-in for other addons (off by default).
- **World map:** a round FQN compass button.

## Safety

- **Safety net:** low health with several enemies shows the way back to where you were safe; adds and runners are named.
- **Careful mode** (off by default): escape way at half health, warnings on elite and much higher targets and for elite or group quests.
- **Death recap** with what killed you and a tip; a warning when your target lies where you died before.
- **Check before a flight:** full bags, worn gear, hearthstone on cooldown.

## Comfort

- **Quest rewards:** the upgrade for your class (armor and weapon types it can use) or the most valuable item gets a border and a small FQN tag.
- Old spell ranks, weapon skills and unspent talent points; mail reminder; sell grey items and repair at merchants (both off by default); quest window summary; one-key flight.
- Streamer bar (off by default), a data broker feed, gold and reputation at the level cap.
- Voice navigation says "Quest done" once when a quest is ready.

## Your journey

- Split times and a level card, safe level range from your fights, learned walking paths and the ghost's path on the map, break hints, riding savings plan, tip of the day.
- **Chapters:** every zone stretch becomes a chapter with time, quests and levels.
- **Records:** quickest quest, most quests per hour, longest streak without a death.
- **Guild race** (off by default): only your level and level time go to FQN users of your guild, and only when you switch it on.

## Fixed

- The start no longer stops on an event this client does not know (LEARNED_SPELL_IN_TAB); events are registered safely everywhere.
- The next action key no longer errors while a quest window is open.
- The character's class was not stored for the chronicle.

## Manual checks

Not yet checked in the real client: all features listed above.

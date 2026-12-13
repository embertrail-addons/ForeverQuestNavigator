# Forever Quest Navigator 0.11.0

FQN now tells you what your reputation quests are worth, remembers where you gather and how your dungeon runs went, and keeps an eye on quest items and failed quests.

## Reputation

- **A real reputation page:** where you stand with each faction (rank and bar), what the quests in your log bring and whether that reaches the next rank, and what the quests you can take add. Every quest row leads you to its giver or turn-in.
- Faction names instead of numbers, also when the game does not know the faction yet; factions with the same quests (the goblin towns) share one block; exalted factions in one line.

## Discovery

- **Items that start a quest:** a hint when one is in your bags and a warning at the merchant.
- **Failed quests:** a card that leads you back to the quest giver.
- **Gathering spots:** where you picked herbs and mined ore, as green and orange dots on the world map (also without a target) and a page that leads you to your most used spot.
- **Dungeon runs:** a card with time, quests, blue items and deaths when you leave; a corpse run does not end the run; best times on a page.
- **Gold per hour while levelling** on the Today page (money plus the vendor value of your loot; selling at a merchant does not count).
- **Vendors in "where is":** `/fqn nearest food` (drink, ammo, reagents, poison, bags, potions, trade goods); the supplies hint in town has a button to the nearest vendor.
- `/fqn check features` now covers every page.

## Smoother

- When only distances change, the quest tracker is rebuilt at most every 3 seconds instead of every second; progress, XP and a new quest still show at once. A new `render:tracker` section in `/fqn perf`.
- Navigator on arrival: the progress ring stays where the arrow was, the text moves left when there is neither, up to four status lines, no gap under the goal line.

## Fixed

- The escape way of the safety net measured the distance wrong after crossing into another zone.

## Manual checks

Not yet checked in the real client: all features listed above.

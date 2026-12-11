# Forever Quest Navigator 0.9.0

FQN now learns how you level, tells you plainly what to do next and keeps its hints calm.

## Leveling pace and next step

- **Your own XP:** FQN keeps XP from kills and from turn-ins apart for each level, together with your questing time (not counted in cities, on flights or while away).
- **Level forecast:** the navigator shows "Level 46 in ~35 min · after 3 turn-ins". It goes through your quests in the order you will do them and counts kills on the way; rested XP is included. It is marked "rough" until FQN knows your pace.
- **`/fqn pace`:** the share of kill and quest XP, XP per hour, minutes per quest, the forecast and the current instruction.
- **Next step:** one clear instruction in the navigator: accept quests at a giver nearby, switch to a better zone (another continent only when it clearly pays off, with flight or ship time), or get new quests when your log runs empty. Guide me sets the arrow to the first quest giver. Uses Questie's quest data.

## Calm hints

- **Hint budget:** hints never appear in combat or at a turn-in, at most one every 90 seconds; the rest wait. Warnings for timed quests and danger still come right away.
- **Right-click on a hint card** mutes that kind; questions get "Don't ask again".
- **What is on (`/fqn active`):** all switched-on extras, the new ones first; switch off with a click, muted ones come back with a click.
- **News tour (`/fqn news`):** a few cards with Try it and Turn off on the first start of a version.

## On the way

- **Quest bundles:** "Here 3 quests: 14 left (…)" when several targets share a camp.
- **Return planner:** with three quests ready: first what is still near, then the hearthstone wait, then time to head back.
- **Before you leave town:** missing food, drink, ammunition, reagents or rogue poison, and a bag forecast from how fast your bags fill.
- **Group need:** quest mob tooltips show what your FQN group mates still need.
- **Navigator:** a progress ring while a quest is under way, the mouse wheel over the title goes through the shown quests, details on mouse-over in the compact view, the turn-in person on a line of its own, the phase symbol in the minimap status.
- **Checks:** `/fqn check features` runs every page and hint once, `/fqn check perf` measures the main jobs and memory.

## Fixed

- Long turn-in names no longer cover the title or the distance.
- NPC names are read safely where the game hides them (instances).

## Manual checks

Not yet checked in the real client: all features listed above.

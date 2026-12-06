# Forever Quest Navigator 0.6.0

Route guidance like a navigation system, help for group mates, the road to level 60 and a calmer main window.

## Navi

- **Flight master and hearthstone:** for targets more than 800 yards away FQN compares walking, flying from the nearest known flight master and using your hearthstone (also with a flight after it). A detour is suggested only when it saves at least a minute and 15 %. The arrow first leads to the flight master ("To the flight master in Crossroads, fly to Ratchet · ~5 min"), then back to the quest after landing.
- **Flight map:** when the flight map opens, a notice names the flight point to choose and its button glows when the flight map uses such buttons. FQN never clicks for you.
- **Learned flight times:** estimates at first, then the real times of your flights, shared by all characters. An unknown flight point on the way is named once.
- **Settings › Way:** "Navi: use flights" and "Navi: use hearthstone". Removing the flight master stop turns the navi off for that quest only.

## Helping group mates

- **Next up › Group (`/fqn mates`):** quests of your FQN group mates that you do not have, with live progress. A click guides the arrow to the nearest target from Questie, marks its mobs on nameplates and says what counts (shared kills, own loot, objects only they can use). FQN stops by itself when the quest is done or the mate leaves the group.
- **Request to share:** for quests you could take as well, one click asks the mate to share; they get a window with a share button and click it themselves.

## Zones and planning

- **To 60 (`/fqn road`):** the way to the level cap in blocks of four levels with zones and dungeons for each block and hours from your XP rate; your last level-ups with play time and zone.
- **Where next:** travel times from your position (flight, walk at your pace, ship or zeppelin), counts the quests of your group mates per zone, ranks dungeon runs in a group and draws a line to the suggested zone on the world map.
- **Zone details:** quests that fit your level but are locked, with the missing pre-quest; chains with the XP still to earn and the next step. Dungeon quest givers outside the dungeon are found; dungeons Questie does not know yet come from the zone facts. New Forever zones are found on every client language.
- **Turn-in round:** ready quests in the best walking order, on the world map too; a far stop next to your hearthstone goes last. Setting "Risky quests last in tours".

## Main window and comfort

- **Quest log page:** quests you could drop, quest items you no longer need, class quests for your level, best reward for your class at the quest giver, a group search text to copy; "almost full" is named once (`/fqn cleanup`).
- **Calmer main window:** one size, sections on top, settings and help at the bottom, settings with categories and one search; the game's Options use the same categories.
- **Day goal** with time left and a bar; zone goal bar in the navigator; `/fqn perf` page with every measured part.
- **`/fqn check ui`** opens every page, filter, zone and dungeon once, invisibly, and lists errors.

## Manual checks

Confirmed in the real client by the user: `/fqn check ui` ran through all 64 views without errors (after it learned to build the zone overview first).

Not yet checked in the real client: the navi (flight master stop, flight map notice and glow, hearthstone, learned times), helping group mates and the share request (needs a second FQN player), the zone detail layout after the overlap fix, and the other new pages listed above.

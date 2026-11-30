# Forever Quest Navigator 0.5.0

Where to quest next and which quests to accept, dungeons that fit your level, a dashboard for Next up and many fixes. Existing settings, quest priorities and notes are kept.

## Where next and which quests to accept

- **Where next** (Zones → Where next, `/fqn where`): compares your zone with the others by XP per hour (Questie's XP estimates, travel time estimated, another continent costs more). When staying gives clearly less, it says so, shows both zones side by side and a plan: turn in here first, travel, and the first stop where several worthwhile quest givers stand together, with **Guide me there**. The zones are ranked with bars; zones that fit your level but have no Questie quests are named too.
- A **zone tip** card after turn-ins or a level-up, once per zone and level, and a short line in the navigator footer while moving on pays off. The setting "Suggest better zones" turns both off.
- **Which quests to accept:** every doable quest gets a verdict - take, if room (beyond your free log slots), group, later (4+ levels above you) or skip (far below you, dungeon or raid). Shown at the quests of a zone on the Zones page and for nearby offers in Next up.
- **Zone facts** for WoW Forever: level range and faction of every zone, new zones like Riverglades (Flusslande), Mount Hyjal and Zephras Isle, and the recommended level of every dungeon including the new ones. Zones of the other faction are never recommended.

## Dungeons

- **Zones → Dungeons** (`/fqn dungeons`) sorts dungeons into fits your level now, later and already below you, with the recommended level and how many group members have quests for each. The detail shows your quests, your group's quests ("Group: Anna 2") and what can still be picked up. A card on a level-up names dungeons that newly fit.

## Main window and navigator

- **Next up:** five tiles (level with rested share, today's forecast, turn-ins, shared group quests, this week) and a help block per quest: Questie's objective summary, mobs to kill, who drops the items, a careful line for elite or much higher quests and the reputation it brings.
- **Notices** page (History → Notices) with every notice card of the session; the sidebar shows the unread count.
- **Settings:** three style cards (minimal, standard, detailed) on top.
- **Zone goals** ("finish Westfall") with progress in the navigator footer, **comfort hints** (supplies when leaving town, timed and escort quests, a long corpse run, a full quest log, bags, leftover quest items, hearthstone and rested XP at inns), arrival time, a compact view while riding, group mates nearby, `/fqn check`, `/fqn alts`, `/fqn week`, `/fqn rep`, an optional status under the minimap and accent colours.

## Fixes

- Lua errors "attempt to compare ... secret number value": player numbers (speed, positions, level, XP) and unit data inside instances (names, GUIDs, dead flags) are read only through secret-safe readers now. This also ends the burst of errors when a mob died in a dungeon group.
- The world map is opened only at maps the client can draw; a dungeon without map art falls back to its zone (it broke Blizzard's map and its world quest provider before).
- Focus/Overview is at the top of the navigator header menu again and works while riding.

## Under the hood

- One shared clock for background polls, the refresh as named and measured stages, a map of the navigator state, 51 unused texts removed, time budgets in CI for the new hot paths and new static checks.

## Manual checks

Confirmed in the real client by the user: the secret-value errors and the dungeon-group error burst were reported and fixed; the old dungeon and "where next" windows were seen and replaced by pages; the world map error from the Zones page was reported and fixed.

Not yet checked in the real client: the items in `release/test-checklist-0.4.0.md` under 0.4.1 and 0.5 additions, "Zone advice and which quests to accept" and the dungeon and zone facts entries - among them the new Where next and Dungeons pages after the latest changes, the zone tip card and the fix for the world map error itself.

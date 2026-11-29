# Forever Quest Navigator 0.4.0

Zone badges on the world map, a quieter navigator while riding, an arrival time, a "Next action" key and many small helpers. Existing settings, quest priorities and notes are kept.

## Fixes

- **Blocked action when searching the game's Options:** searching the game's Options no longer makes WoW block `IsUserOAuthed()` and blame FQN. The game's Options only get standard checkboxes, sliders and dropdowns now; everything the former buttons opened is in the main window (`/fqn tools`), in `/fqn commands`, and in the new commands `/fqn reset` and `/fqn reset appearance`.
- **"Next up"** lists the whole quest log minus skipped quests, so its turn-in count matches the navigator footer.

## World map

- **Zone badges** on continent maps: the number of quests that fit your level, on a dark plate above Questie's pins. The frame colour shows the difficulty for your level; zones on your current route get a small arrow. **Left-click** opens the zone map, **right-click** shows the zone in FQN.
- **Compact FQN controls:** one small "FQN" button (legend, route line, zone badge filter — fitting quests, quests in my log, off — and clear markers) and an "x" that clears FQN's markers.
- **Zone maps** show one card "FQN · N fitting · M in log"; hovering names the nearest quest giver.

## Navigator

- **Arrival time** next to the distance in the arrow bar ("· 3 min"), from your learned pace or your mount speed.
- **Compact while riding:** only arrow, target and distance while mounted.
- **Quest item cooldown** as a number on the item icon, greyed while it runs; the Mark targets window shows the swipe and remaining time too, also in combat.
- A finished objective flashes green; objective bars are thicker and light up when the counter goes up.
- In a group: mates on the shown quest with their distance ("Nearby: Anna 120 yd").
- Right-click on the header opens the quest menu of the shown quest, with "Share with group" and, with TomTom, "Send to TomTom".
- New key binding **"Next action"** (Key Bindings → AddOns): uses the quest item, else marks the next quest mob or the turn-in NPC, else opens the map.
- Optional: fade the navigator in cities, inns and on flights; collapse Questie's tracker while the navigator is shown; a small status card under the minimap.

## Main window

- **Quest chains** tab, started chains first. **Zones → Dungeons:** quests in your log for the dungeon and "Guide me to the entrance". A notice when a zone is nearly done, with the next zone of the plan.
- **Next up:** "Why" as short lines (full text on hover), quests your group also has in their own section, reward icons that beat your gear with a green frame, class and profession tags, the current hearthstone suggestion.
- **Session page:** XP per 15 minutes as bars, milestones (quests today, zones finished, streak), today's goal and a forecast of what is still realistic today.
- **Settings** start with eight essentials; search and "show all" reach the rest. New: colour-blind colours, larger controls, accent colour, comfort hints.
- One-time hints after the update point at Zones, the search and the new key binding.

## Hints

- Bags nearly full before a collect quest; leftover quest items after a turn-in; a hearthstone suggestion at inns in zones with many quests; a class trainer reminder on even levels; cards at 10, 25, 50 and 100 quests in a day.

## Performance

- The Questie data source is built once per session; the world map badge layer skips unchanged passes; group mate distances use no cache.

## Manual checks

Confirmed in the real client by the user: no new `IsUserOAuthed()` entry in `/fqn problem` after the Options fix; the navigator, Mark targets window, navigation bar and main window of an earlier 0.4.0 build (five screenshots; the polish they led to is not yet re-checked); the zone badges on a continent map (screenshot, which led to the readable badges, the compact controls and the click change).

Not yet checked in the real client: the items in `release/test-checklist-0.4.0.md` not listed above — among them the "Next action" key, the badge click change, arrival time, riding view, the comfort hints, the zone map card, group mate distances, the minimap status and the accent colours.

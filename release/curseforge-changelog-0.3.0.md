# Forever Quest Navigator 0.3.0

A new look and a new main window, plus a zone overview for the whole world. Existing settings, quest priorities and notes are kept.

## New look

- **Design kit:** every FQN window uses the same building blocks: section captions with a thin line, compact quest rows with a difficulty dot, status chips, value tiles and one accent colour (ember in the Graphite design) only for the main action and the current selection.
- **Navigator (guided view):** compass logo and "FQN" in the header with flat symbol buttons; the level in its difficulty colour without brackets and the difficulty as a chip; white objective names instead of gold; "Map" as the main action with "…" and "?" next to it. "Next" is one compact line with its symbol, distance and menu ("Skip" is in that menu). The area is shown as chips ("4 to turn in here", "2 to accept", "2 active", XP) instead of five text links; at the bottom "More nearby" and "Plan ›". No extra "on the way" or "ready to turn in" line under the title. Distances without "~".
- **Navigation bar and Mark targets window** follow the same style: thin frame, accent edge, accent direction arrow and progress.
- **Notice cards:** short notices (quest ready, turn-ins nearby, dangerous mobs, instance quests, zone done) appear as small cards at the top of the screen instead of chat lines. Setting "Show notices as cards" switches back to chat.

## New main window (`/fqn tools`)

Six sections instead of 22 pages:

- **Next up:** "Now" lists what you can do (ready to turn in, in your log, accept nearby) with icons and thin progress bars; the selected quest shows a small zone map with target and your position, XP, distance, objectives, the reason, the quest item, reward icons, your note and "Guide me there". "All quests" is the quest finder. Arrow keys and Enter work while the mouse is over the list.
- **Zones (new):** every zone from Questie with the quests your character can take now, quests in your log, done / total as a progress bar and quests coming in one or two levels. Filters: my level, open, all, dungeons. A level plan ("Your way to level 36: Desolace (14) → …"), quest chains with their step, a zone map and "Guide me to the nearest quest giver". Built zone by zone in the background and refreshed after turn-ins and level-ups; a notice card tells you when you finished every quest available in a zone.
- **Route:** tour, suggestions, outing, adventure and detour as tabs.
- **History:** session overview with tiles, and "Your adjustments" (recent changes, temporary feedback and saved access points in one list).
- **Settings:** options and appearance (profiles, preview, sharing); colour designs show swatches.
- **Help:** overview, what's new and commands on one page.
- **Search** in the sidebar finds quests, commands and settings. **Ctrl + mouse wheel** over the sidebar (or the setting "Main window size") scales the window 70–130 %. Level and XP progress at the bottom of the sidebar.

## Manual checks

Confirmed in the real client by the user: the redesigned guided navigator (two screenshots, fine-tuned after each).

Not yet checked in the real client: the last navigator fine-tuning, the restyled navigation bar and Mark targets window, the new main window pages (Next up, Zones, Search, Your adjustments, Help), the notice cards, the zone map tiles and how long the first zone overview build takes with the full quest database.

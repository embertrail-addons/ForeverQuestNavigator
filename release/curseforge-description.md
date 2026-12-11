# Forever Quest Navigator

**Know which quest to do next, and get there.**

Forever Quest Navigator (FQN) is a quest companion for **World of Warcraft: Forever 1.60.1**. It looks at all your accepted quests across zone borders, recommends what to do next and guides you there with an arrow, distances and map markers. You stay in control: FQN never accepts, completes or turns in quests for you.

**New in 0.9.0:** a level forecast from your own XP from kills and quests, one clear next step (accept quests, switch zone or even continent when it pays off), calm hints you can mute with a right-click, quest bundles, a return planner and supplies before you leave town. **0.8.0:** the quest phase at a glance, planning pages, learned ways, a journal, waypoints and tooltip hints. The full list for each version is in the changelog of its file (Files tab).

## At a glance

*   **One recommendation, clearly explained:** FQN weighs distance, level, XP per minute, the way to the turn-in, follow-up quests and nearly finished quests, and tells you why.
*   **Guided all the way:** a direction arrow with distance and arrival time, numbered stops and a route line on the world map.
*   **The whole world in view:** every zone with the quests your character can take now, a level plan and quest chains.
*   **Mark the right mobs:** one click or key marks the next quest mob or the turn-in NPC.
*   **Light and quiet:** smooth in cities, quiet in combat, dungeons, on flights and while riding.

## The navigator

*   Shows the recommended quest with its difficulty, objectives with progress bars, distance and XP. One main action (map), the next step in one line and the area as small chips ("3 to turn in here", "2 to accept").
*   A movable direction arrow follows the current target, with a progress bar for the current leg and the arrival time from your own learned pace. Optionally an arrow on the minimap edge and a small status card under the minimap.
*   Quest items you have to use get a button with count and the remaining cooldown on the icon, also when the item sits in your bags.
*   When one mob counts for two quests (kill murlocs and collect murloc eyes), both show with their progress.
*   Ghost runs: corpse navigation takes priority; quest navigation resumes after resurrection.
*   Right-click the header for the quest menu: open the map, pin, skip, share with the group, send to TomTom.

## The main window (`/fqn tools`)

*   **Next up:** what you can do now (ready to turn in, in your log, nearby offers), with a small zone map, rewards (upgrades framed green), your note and the reason for each quest.
*   **Zones:** every zone from Questie with the quests you can take now, done / total, quests unlocking soon, a level plan ("Your way to level 36: …"), quest chains, dungeons with their entrance and "Guide me to the nearest quest giver".
*   **Where next:** compares your zone with the others by XP per hour, says when moving on pays off and plans it (turn in here, travel, first stop with "Guide me there"). Every quest of a zone gets a verdict: take, if room, group, later or skip. Dungeons are sorted by how they fit your level, with your group's quests.
*   **Route:** your own tour of up to 20 quests, suggested outings that combine pickups, objectives and turn-ins, and temporary detours.
*   **History:** session overview with XP per hour, milestones, a daily level goal, a forecast of what is still realistic today, and your recent adjustments with undo.
*   **Settings** start with eight essentials; search and "show all" reach everything else. **Help** collects commands and what's new.
*   A search in the sidebar finds quests, commands and settings.

## World map

*   On continent maps, every zone with quests for you gets a badge with the number of fitting quests. The frame colour shows the difficulty for your level; zones on your route get an arrow. Left-click opens the zone, right-click shows it in FQN.
*   On zone maps, a small card shows fitting quests, quests in your log and the nearest quest giver.
*   FQN pins for the current target, numbered upcoming stops and a route line. One small FQN button holds the legend, the route line, the badge filter and "clear markers".

## Marking targets

*   The **Mark targets** window lists the mobs of your active quest (including every mob that drops a needed item) or its turn-in NPC. One click targets and marks it.
*   Quest marks with progress (for example 3/8) above quest mobs' nameplates, a loot reminder, respawn estimates and warnings for elite or much stronger mobs.
*   Key binding **"Next action"**: uses the quest item, else marks the next quest mob or the turn-in NPC, else opens the map.

## Helpful hints

Short notice cards at the top of the screen: quest ready to turn in, turn-ins nearby, a zone nearly or completely done, dungeon quests when you enter, bags nearly full before a collect quest, leftover quest items after a turn-in, the hearthstone at a good inn, the class trainer on even levels and daily milestones. Prefer chat? One setting turns the cards into chat lines.

## Playing in a group

*   Quests your group members also have get their own section in "Next up"; the navigator shows mates on your quest with their distance.
*   **Share with group** offers a quest to party members; your tour order can be shared too, and members confirm before anything changes.
*   **What is sent:** with "Share quest progress with my group" on (default), FQN sends your active quest IDs, objective counts (for example 3/5) and your current target quest to your own party or raid only, at most every 3 seconds and never during combat. A click on a quest you could take too sends a share request (quest ID and that member's name). Nothing is saved, and a member's data is dropped when they leave. With the setting off, FQN sends no addon messages.

## Make it yours

*   Simple mode for a calm start, expert mode for tours, planning and history.
*   Text size, width, height, opacity and window size; three colour designs, accent colours, high contrast, colour-blind colours and larger controls.
*   Position everything with guides (`/fqn arrange`), use per-character profiles and share display settings as a code.
*   Optional: fade the navigator in cities, inns and on flights; collapse Questie's tracker while the navigator is shown.
*   Available in **English, German, French, Spanish, Italian, Portuguese** and **Russian** (Russian on Russian clients).

## Getting started

Install FQN and restart WoW. New installations start with a short setup. The **FQN minimap button** switches display modes; right-click it for common commands, drag it to move it.

Key bindings are under **Key Bindings → AddOns**, among them "Next action", "Target and mark the next quest mob" and "Show/hide mark targets window".

Useful commands:

*   `/fqn` — show or hide the navigator
*   `/fqn tools` — the main window
*   `/fqn zones` — zone overview
*   `/fqn find [text]` — search quests
*   `/fqn menu` — all commands, searchable
*   `/fqn settings` — settings with search
*   `/fqn goal 40` — level goal for today
*   `/fqn setup` — run the setup again
*   `/fqn problem` — copyable problem report

## Questie integration

FQN works with the game's quest log and map data on its own. For spawn locations, nearby quest offers, the zone overview and follow-up planning, install the **Forever-compatible versions of Questie and QuestieDB**. TomTom is optional.

## How to read the recommendations

Distances, routes and arrival times use known coordinates and straight lines; they do not know every mountain, cave or flight path. Missing targets stay marked as unknown, and XP marked with `~` is an estimate. Outdoor elite and group quests are included; unfinished dungeon, raid and PvP objectives are left out of normal recommendations, completed ones stay available for turn-in.

Source code, documentation and issue reports: [GitHub](https://github.com/embertrail-addons/ForeverQuestNavigator).

**License: All Rights Reserved.**

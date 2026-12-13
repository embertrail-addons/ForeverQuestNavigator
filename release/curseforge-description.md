# Forever Quest Navigator

**Know what to do next, and get there.**

Forever Quest Navigator (FQN) is a levelling companion for **World of Warcraft: Forever 1.60.1**. It looks at all your accepted quests across zone borders, recommends what to do next and guides you there with an arrow, distances and map markers: to quest mobs, quest givers, attunement steps, dungeon entrances, the nearest innkeeper or vendor and your gathering spots. You stay in control: FQN never accepts, completes or turns in quests for you.

**New in 0.11.0:** a **reputation page** that shows your rank with each faction and whether your quests reach the next one; hints for items that start a quest and for failed quests (with the way back to the giver); **gathering spots** on the world map; **dungeon runs** with best times; gold per hour while levelling; vendors in "Where is ...?"; a calmer navigator on arrival and a lighter tracker while walking.

**New in 0.10.0:** pages in the main window with a **Today** page; the arrow to the nearest innkeeper, mailbox or flight master; attunements, class quests and dungeon quests that lead to their givers; a **safety net**; quest rewards marked for your class; guides, chapters, records and an opt-in guild race. The full list for each version is in the changelog of its file (Files tab).

## At a glance

*   **One recommendation, clearly explained:** FQN weighs distance, level, XP per minute, the way to the turn-in, follow-up quests and nearly finished quests, and tells you why.
*   **Guided all the way:** a direction arrow with distance and arrival time, numbered stops and a route line on the world map, `/way` even without TomTom.
*   **Your levelling in numbers:** a level forecast from your own XP, split times per level, gold per hour, a Today page and one clear next step.
*   **Safer questing:** a way out when a fight goes wrong, warnings for adds, elites and places where you died before.
*   **Light and quiet:** smooth in cities, calm hints that never come in combat or at a turn-in, quiet in dungeons, on flights and while riding.

## The navigator

*   Shows the recommended quest with its difficulty, objectives with progress bars, distance and XP, plus a level forecast ("Level 46 in ~35 min · after 3 turn-ins") and one clear next step: accept quests here, switch zone or continent when it clearly pays off, or get new quests.
*   A movable direction arrow follows the current target, with a progress ring, the arrival time from your own learned pace and optional spoken directions ("Quest done" when a quest is ready).
*   Quest items you have to use get a button with count and cooldown, also from your bags. The key binding **"Next action"** uses the quest item, marks the next quest mob or turn-in NPC, or opens the map.
*   Ghost runs: corpse navigation takes priority; quest navigation resumes after resurrection.

## The main window (`/fqn tools`)

Everything is a page with tiles, sections and clickable rows: a click leads you there. Back and forward work like in a browser, and FQN reopens the page you had open last.

*   **Next up:** what you can do now (ready to turn in, in your log, nearby offers), with rewards, your note and the reason for each quest.
*   **Progress:** **Today** (level, rested XP, streak, goal, forecast, gold per hour and what needs a look), the level forecast, a plan for tonight, split times, your trend and the week.
*   **Goals:** **attunements** with every chain step (a click leads to the quest giver, or the dungeon entrance), **class quests**, **dungeon quests** with the entrance and "post to group", **Where is ...?**, guides, **gathering spots** and **reputation**.
*   **Reputation:** where you stand with each faction, what the quests in your log and the quests you can take bring, and whether that is enough for the next rank; every quest leads you to its giver.
*   **Story:** journal, **chapters** (every zone stretch with time, quests and levels), **dungeon runs** with time, quests, blue items, deaths and best times, **personal records**, your characters and the **guild race**.
*   **Zones** and **Where next:** every zone from Questie with the quests you can take now, a level plan, quest chains and dungeons; when moving on pays off and how.
*   **Route, history, settings and help**, all with search. "Copy as text" works on every page.

## Finding your way

*   **Where is ...? (`/fqn nearest inn`, `mailbox`, `flight`, `repair`, `food`, `ammo`, ...):** the arrow to the nearest innkeeper, flight master, mailbox, repair merchant, banker, auction house, class trainer, weapon master, stable master, spirit healer or meeting stone of your faction, and to vendors for food, drink, ammunition, reagents, poisons, bags, potions and trade goods.
*   **Gathering spots:** FQN remembers where you picked herbs and mined ore and shows them as green and orange dots on the world map; the page leads you to your most used spot.
*   **Guides:** follow the route of your fastest character, or import a simple text guide; every step is clickable.
*   **World map:** zone badges with the number of fitting quests, a card with the nearest quest giver, FQN pins, numbered stops and a route line. The round FQN compass button holds the legend, the forecast, attunements and "clear markers".
*   **Learned ways:** FQN remembers the paths you walk and prefers them; a TomTom stand-in for other addons is available (off by default).

## Safety

*   **Safety net:** low health with several enemies shows the way back to where you were safe; adds and runners are named.
*   **Careful mode** (off by default, for cautious and hardcore players): the escape way at half health, warnings for elite and much higher targets and for elite or group quests.
*   **Death recap:** what killed you and a tip; a warning when you come near, or head for, a place where you died before.
*   **Before a flight:** full bags, worn gear or a hearthstone on cooldown are named at the flight master.

## Comfort

*   **Quest rewards:** the upgrade for your class (only armor and weapons it can use) or the most valuable item gets a border and a small FQN tag.
*   Old spell ranks, weapon skills and unspent talent points; mail reminder; selling grey items and repairing at merchants (both off by default); a quest window summary; one-key flight.
*   Short hint cards: quests ready to turn in, turn-ins nearby, bags filling up, leftover quest items, items in your bags that start a quest (and "do not sell" at the merchant), failed quests with the way back to the giver, supplies before you leave town (with a button to the nearest vendor), the hearthstone at a good inn, the class trainer. At most one every 90 seconds; right-click mutes a kind. `/fqn active` lists every extra with a switch.
*   At the level cap: gold per hour, reputation and the next attunement step. A streamer bar (off by default) and a data broker feed for Titan Panel, ElvUI and Bazooka.

## Marking targets

*   The **Mark targets** window lists the mobs of your active quest (including every mob that drops a needed item) or its turn-in NPC; one click targets and marks it.
*   Quest marks with progress (for example 3/8) above quest mobs' nameplates, a loot reminder, respawn estimates and warnings for elite or much stronger mobs.

## Playing in a group

*   Quests your group members also have get their own section; the navigator shows mates on your quest with their distance, and quest mob tooltips show what your mates still need.
*   **Share with group** offers a quest to party members; your tour order can be shared too, and members confirm before anything changes.
*   **What is sent:** with "Share quest progress with my group" on (default), FQN sends your active quest IDs, objective counts (for example 3/5) and your current target quest to your own party or raid only, at most every 3 seconds and never during combat. A click on a quest you could take too sends a share request (quest ID and that member's name). Nothing is saved, and a member's data is dropped when they leave. With the setting off, FQN sends no group messages.
*   **Guild race** (off by default): only when you switch it on, FQN sends your level and the time of your last level to FQN users of your guild and shows a board. Nothing else is sent.
*   "Post to group" on the dungeon page writes your dungeon quests into party chat only when you click it.

## Make it yours

*   Simple mode for a calm start, expert mode for tours, planning and history; a short news tour shows what is new in each version.
*   Text size, width, height, opacity and window size; colour designs, accent colours, high contrast, colour-blind colours and larger controls.
*   Position everything with guides (`/fqn arrange`), use per-character profiles and share display settings as a code.
*   Available in **English, German, French, Spanish, Italian, Portuguese** and **Russian** (Russian on Russian clients).

## Getting started

Install FQN and restart WoW. New installations start with a short setup. The **FQN minimap button** switches display modes; right-click it for common commands, drag it to move it.

Key bindings are under **Key Bindings → AddOns**, among them "Next action", "Target and mark the next quest mob" and "Show/hide mark targets window".

Useful commands:

*   `/fqn` — show or hide the navigator
*   `/fqn tools` — the main window
*   `/fqn today` — what matters now
*   `/fqn nearest inn` — arrow to the nearest innkeeper (also mailbox, flight, repair, bank, food, ammo, ...)
*   `/fqn pace` — level forecast
*   `/fqn attune` — attunements, step by step
*   `/fqn classquests` — class quests
*   `/fqn guide` — guides
*   `/fqn gathering` and `/fqn runs` — gathering spots and dungeon runs
*   `/fqn way 45 60` — a waypoint
*   `/fqn menu` — all commands, searchable
*   `/fqn settings` — settings with search
*   `/fqn problem` — copyable problem report

## Questie integration

FQN works with the game's quest log and map data on its own. For spawn locations, quest givers, nearby offers, the zone overview, attunement and class quest pages, "Where is ...?", vendors, reputation rewards and follow-up planning, install the **Forever-compatible versions of Questie and QuestieDB**. TomTom is optional.

## How to read the recommendations

Distances, routes and arrival times use known coordinates and straight lines; they do not know every mountain, cave or flight path. Missing targets stay marked as unknown, and XP or times marked with `~` are estimates. Outdoor elite and group quests are included; unfinished dungeon, raid and PvP objectives are left out of normal recommendations, completed ones stay available for turn-in.

Source code, documentation and issue reports: [GitHub](https://github.com/embertrail-addons/ForeverQuestNavigator).

**License: All Rights Reserved.**

# In-game test checklist — 0.4.0

Tick what you saw working in the real client. Everything starts after a full game restart (new files).

## Navigator
- [ ] Header: compass logo and "FQN"; settings, minimize and close are grey symbols.
- [ ] Right-click on the header opens the quest menu of the shown quest, with "Navigator view" inside.
- [ ] A finished objective flashes green for a moment.
- [ ] "?" opens the details with a small zone map (target pin, your position, line).
- [ ] Quest item: the remaining cooldown is a number on the icon; the icon is grey while it runs.
- [ ] "1 Abgabe hier" in the singular; chips and "Planen ›" open the right pages.

## Key binding "Next action" (Key Bindings → AddOns)
- [ ] With a quest item to use: the key uses the item.
- [ ] Without an item, at mobs: the key targets and marks the next quest mob.
- [ ] At a turn-in NPC: the key targets and marks the NPC.
- [ ] Otherwise: the key opens the map at the target.

## Mark targets window
- [ ] Many mobs for one counter: "0/10" once in the header.
- [ ] Item cooldown: swipe and remaining time at the right, also in combat.

## Main window (/fqn tools)
- [ ] One-time hints point at Zones, search and help after the update; "Got it" closes them.
- [ ] Next up: ready-to-turn-in count matches the navigator footer; "Why" shows short lines, full text on hover.
- [ ] Group: quests your group also has appear under "With your group"; "Share with group" in the quest menu.
- [ ] Reward icons that beat your gear have a green frame.
- [ ] Zones: badges with numbers on continent maps; click opens the zone.
- [ ] Zones → Dungeons: quests in your log for the dungeon and "Guide me to the entrance".
- [ ] Quest chains tab lists started chains first.
- [ ] Sidebar: today's goal above the level bar; session page "Goal: next level today".
- [ ] Session page: XP per 15 minutes as bars; milestones line.
- [ ] Settings start with eight essentials; "Colour-blind colours" and "Larger controls" (after /reload) work.

## Options and other addons
- [ ] Searching the game's Options does not add a new IsUserOAuthed() entry in /fqn problem.
- [ ] "Collapse Questie tracker while the navigator is shown" collapses and restores Questie's tracker.
- [ ] With TomTom: "Send to TomTom" in the quest menu sets a TomTom arrow.
- [ ] Even-level level-up: a card reminds you of the class trainer.

## World map (after the screenshot fix)
- [ ] Zone badges on continent maps sit above Questie pins: dark plate, green frame, white number.
- [ ] Bottom left on the map only a small "FQN" button and an "x"; FQN opens legend / route line / clear markers.

## Map, navigator and comfort (14 ideas)
- [ ] Continent map: badge frame is green/orange/red/grey by difficulty; zones on your route have a small arrow.
- [ ] FQN menu on the map: "Zone badges" switches between fitting quests, quests in my log and off.
- [ ] Zone map: one card at the top "FQN · N fitting · M in log"; hover names the nearest quest giver.
- [ ] Arrow bar: distance plus arrival time ("· 3 min") once the target is a minute or more away.
- [ ] Mounted: navigator shows only arrow, target and distance; details return after dismounting.
- [ ] An objective counter going up makes its bar light up briefly.
- [ ] Session page, goal section: "Still realistic today (~N min): ..." after a few turn-ins.
- [ ] At an inn in a zone with many quests (not your hearth zone): hearthstone suggestion, once.
- [ ] 2 or fewer free bag slots before a collect quest: warning card, once per quest.
- [ ] After a turn-in: leftover quest items in the bags are named (quest starters are not).
- [ ] In a group: "Nearby: Name 120 yd" for mates on the shown quest.
- [ ] Setting "Status under the minimap": small card with target, distance and arrival time, also with the navigator closed.
- [ ] Setting "Accent colour": Frost/Nature/Arcane/Ember recolour bars and highlights; "From the design" restores.
- [ ] Continent map: badges are small; left-click on a badge opens the zone map, right-click shows the zone in FQN.

## 0.4.1 additions
- [ ] /fqn check lists FQN's features with OK or a tip; no Lua error.
- [ ] Leaving a city or inn with few food/drink (mana class) or ammunition (hunter): supplies card once.
- [ ] Timed quest: "Time left: m:ss" in the navigator; warning cards at 5 and 1 minute.
- [ ] Accepting an escort or event quest: one hint card.
- [ ] Releasing far from the corpse: one card about the spirit healer.
- [ ] Quest log becomes full: card with the quests easiest to give up; /fqn cleanup shows the list.
- [ ] In a group with shared dungeon quests: one card; /fqn dungeons shows who needs what and pickups.
- [ ] Quest menu of an elite/group quest: "Group search text" opens the chat box with the text (not sent).
- [ ] /fqn alts lists your characters after logging in with each; /fqn week shows the last seven days.
- [ ] With /console scriptErrors 1: no Lua error while riding, in instances or in groups.

## 0.5 additions
- [ ] Main window → History → Notices: every card of the session; the History entry shows the unread count until opened.
- [ ] Next up: five tiles on top (level with rested share, today, turn-ins, group, week).
- [ ] Next up detail: "Goal / Kill / ... drops from ..." lines, a careful line for elite or much higher quests, reputation.
- [ ] Settings page: three style cards on top; a click applies the look (undo in History), the active one shows ">".
- [ ] World map badge tooltip lists up to five fitting quests.
- [ ] Inn: one card about collecting rested XP when logging out there.
- [ ] Zones → a zone → "Set as zone goal": progress in the navigator footer; a card when the zone is done. /fqn zonegoal and /fqn rep work.
- [ ] Smart key, auto-fade and world map badges still react as before (now on the shared clock); /fqn perf lists tick:* entries.

## Zone advice and which quests to accept
- [ ] In a zone with only a few green quests left while another zone has many fitting ones: one card "Zone tip: ..." after a turn-in or level-up.
- [ ] Navigator footer: "<zone> pays off more" while switching clearly pays off.
- [ ] Main window → Zones: "Recommended:" on top with that zone and the numbers here; the zone row has a "Recommended" chip.
- [ ] Zone detail: quests sorted with chips take / if room / group / later / skip; "Guide me" leads to the densest group of quest givers.
- [ ] Next up, a nearby offer: "Accept? take – good XP" (or the reason to skip).
- [ ] Zones → Where next (also /fqn where): verdict on top, here vs recommended zone as tiles, numbered steps with "Guide me there" and "Show the zone", zones ranked by XP/h with bars, zones without Questie quests at the bottom. The setting "Suggest better zones" turns card and footer line off.
- [ ] Zones page, a zone: subtitle shows "zone 40-50"; a starting zone of the other faction says so.
- [ ] Riverglades (Flusslande) shows its range 35-45 and a difficulty colour; /fqn where lists fitting zones without Questie quests.
- [ ] /fqn dungeons opens Zones → Dungeons: sections "Fits your level now / Later / Already below you", a level chip per dungeon, "group: n" when mates have quests for it; detail tiles (recommended level, in log, group members, still to pick up) and "Group: Anna 2". A level-up that brings new dungeons shows one card.

## 0.6 additions
- [ ] /fqn check ui opens every page and Zones view once (invisible) and reports "n views OK, 0 errors"; no Lua error pops up.
- [ ] Where next: steps say "Fly to <flight point>", "Take the ship" or "Walk (~n min)"; minutes look plausible for your known flight points.
- [ ] Main window -> Zones -> Road to 60 (/fqn road): blocks of 4 levels with up to two zones, dungeons and hours; clicking a block shows its zone.
- [ ] Zone detail: section "Still locked" lists quests of your level that need a pre-quest ("needs: <title>").
- [ ] Next up with several ready turn-ins: numbered 1., 2., ... nearest first; a far stop near your hearthstone is last and marked "by hearthstone".
- [ ] Setting "Safe route order" on: elite/group quests move to the end of the route preview when the detour is small.
- [ ] In a group with another FQN user: zones where the mate has quests rank higher in Where next.
- [ ] Zones -> Dungeons lists Forever dungeons without Questie data (no map, no entrance) with their recommended level.
- [ ] World map: a line from your position to the recommended zone on the same continent.
- [ ] Tracker: the zone goal shows as a bar.
- [ ] /fqn perf opens the performance page (slowest first, "Copy as text").
- [ ] /fqn check: line "New Forever zones and dungeons known by ID" (lists which ones Questie knows by key, or the hint).
- [ ] French/Spanish/Italian/Portuguese/Russian client: Mount Hyjal shows its range 55-60.

## Calmer UI and 0.7 additions
- [ ] Main window keeps one size on every page; content is centred; Settings and Help sit at the bottom of the sidebar; "<" next to the page title goes back.
- [ ] Sidebar groups: Next (Next up, Finder, Quest log), Atlas (Zones, Where next, Road to 60, Chains), Route, Progress (Session, Notices), Settings, Help.
- [ ] Settings window: categories on the left (Basic, General, Window, Way, Advice, Hints, Group, Look); style cards only on Look; search finds settings of all categories.
- [ ] Game Options -> AddOns -> Forever Quest Navigator: subcategories per category (if the client offers them); no Lua error, no taint warning.
- [ ] /fqn log: quest log page with room (used/40), quests worth dropping (with reasons, group quests without a group), class quests and the group search button.
- [ ] With 37 of 40 quests: notice "log almost full" appears once; it shows again only after you drop below and fill up again.
- [ ] Reward choice (quest turn-in with several items): the hint names the best choice for your class, or nothing if no item is an upgrade.
- [ ] A class quest for your level appears as a notice once (setting "Class quest hint").
- [ ] Zones -> Chains: open chains show the XP still to earn and are sorted by it; tooltip names the next step.
- [ ] Day goal: the tracker/sidebar shows a bar and the time left at your current XP per hour.
- [ ] Road to 60 -> "Your way so far": after a level-up the level appears with play time and zone; average per level shows after two levels.
- [ ] In a group: Where next lists a dungeon (tag "Dungeon", recommended level) but never as the zone to switch to.
- [ ] Next up with ready turn-ins: the world map draws the turn-in round (when no outing is running).
- [ ] Group with another FQN user: mates show "done" or "(now)" on shared quests; as leader the first outing shows the "share your route" notice.

## Navi and helping group mates
- [ ] Shown quest far away (> 800 yd) with a known flight master near you and one near the target: the arrow leads to the flight master first ("Flight master: <name>"), the status reads "To the flight master in X, fly to Y · about n min".
- [ ] At the flight master the status says "Talk to the flight master: fly to Y"; the flight map names Y with minutes and Y's button has a glow (if the flight map has buttons).
- [ ] After landing, the arrow points to the quest again. Second flight on the same route: the minutes match the real flight time.
- [ ] Short ways or flights that save little: no flight master stop. Settings -> Way -> "Navi: use flights" off: never a flight master stop.
- [ ] Hearthstone ready and the inn close to the target: status suggests the hearthstone (setting "Navi: use the hearthstone").
- [ ] An unknown flight point on the way: one notice "Flight point X is on your way".
- [ ] Removing the flight master stop by hand: no new stop for this quest; the next quest gets the navi again.
- [ ] Group with an FQN mate who has a quest you lack: Main window -> Next -> Group (/fqn mates) lists it with the mate and live progress.
- [ ] Click it: banner "You help Anna: ..." and the tips (kills count / let them loot / only they can use objects); the arrow leads to the nearest target; its mobs are marked on nameplates.
- [ ] Mate finishes the quest or leaves: notice and the arrow goes back to your quests. "Stop helping" ends it too.
- [ ] Section "You could take these too": click sends a share request; the mate sees "Share a quest" with a Share button, and Share uses the game's quest sharing.

## Objective focus, field notes, group route and new looks
- [ ] Quest with two kill objectives: kill a mob of the other objective; the current objective (and the arrow) switches to it within a few seconds.
- [ ] In combat all open objectives stay listed. Settings -> Navigator window -> "Quiet view: in combat / while riding / on flights / in instances": Everything, All open objectives or Current objective only work as named.
- [ ] Objective cards: each objective has a symbol (skull, bag, gear, map); other open objectives show their distance ("0/3  180 yd").
- [ ] Spawn memory: after making progress on an objective in a spot, coming back later the navigator prefers that spot; the hint reads "Seen here before". Works on a second character too.
- [ ] Crowded camp: with 3+ other players on nameplates at the objective and no progress for 90 s, the "Crowded camp" question offers another known area (needs player nameplates).
- [ ] /fqn time 30: tour plus time plan; near the end a notice to turn in and log out at an inn, the navigator status shows the minutes left; /fqn time off stops it.
- [ ] Hearthstone bound in a zone you have finished while you quest in another zone with 4+ quests: one notice to bind at the innkeeper here.
- [ ] With Mining or Herbalism and no gathering tracking active: one notice per session to turn it on at the minimap.
- [ ] Respawn: after killing a named quest mob, the navigator shows "<name> back in about m:ss"; after you saw it come back once, the time matches what you saw.
- [ ] Group (party) with a mate far behind, dead or on a flight: the navigator status says so ("Anna is 400 yd behind: wait").
- [ ] Group page -> "Share group route": shared quests in walking order are added to your tour; FQN mates get the tour offer (also /fqn grouproute).
- [ ] Settings -> Way -> Arrow style: Classic, Compass (ring) and Bold needle; "Arrow colour by situation": yellow on the way, green at the target, blue at a flight master stop.
- [ ] Settings -> Navigator window -> "Edge bar instead of the window": one line at the top edge with arrow, objective and distance; the window closes; off brings it back.
- [ ] /fqn problem: the report lists situation and other loaded addons; after an FQN Lua error a notice points to /fqn problem once.
- [ ] /fqn check ui: the report includes navigator:combat, navigator:riding, navigator:flight and navigator:instance without errors; the note on zones without a world map image lists no dungeons or raids.
- [ ] Fly to another zone than the suggested quest's (e.g. suggestion in the Barrens, fly to Tanaris): after landing a notice "Landed in Tanaris: suggesting ..." and the navigator shows that quest ("Suggested after landing in this zone"). Flying to the suggested quest's zone changes nothing; with no accepted quest there, the notice points to the quest finder.
- [ ] Same flight chosen on the flight master's map: already at take-off a notice "Flight to Tanaris: suggesting ..." and the flight view shows that quest; after landing no second notice.

## Ways, planning and the story of a character

- [ ] Learned ways: walk around an obstacle (a ridge, a river with one bridge) once, then from the start to a target behind it: the arrow leads along your way ("Your own way: ... yd") instead of into the obstacle. Works on a second character too.
- [ ] Trail on the minimap: a few yellow dots show the next part of the way; with a rotating minimap they turn with you.
- [ ] Danger: a target behind a zone far above your level gives one warning and the status "Careful: <zone> (from level X) on the way". After dying twice at one spot, coming back warns "You died here 2 times before".
- [ ] Settings -> Way -> "Spoken directions": the game speaks "200 yards, left" and "You have arrived" (or plays short tones if the client cannot speak).
- [ ] Settings -> Navigator window -> "Ring around the screen centre": small arrows around your character point to each open objective, the current one larger.
- [ ] Game in the background (alt-tab), a mob attacks: the taskbar icon flashes.
- [ ] Enter a capital (or head for one): a notice lists turn-ins, class trainer at an even level, profession trainer near the skill cap, bank items and repair; /fqn city shows the list in order.
- [ ] Open the bank once with quest items inside, then accept a quest that needs them: "You have N <item> in the bank (for <quest>)".
- [ ] /fqn levelgoal 25 60: says whether level 25 fits into 60 minutes at your pace and starts the time plan.
- [ ] Working on a kill or item quest: the navigator shows "About N min left" and after a few kills "about 1 in N drops it".
- [ ] Second character of the same faction: after a turn-in a notice compares your time with the first character and names what it did next; /fqn altroute lists its order in the zone.
- [ ] Group with FQN: for a shared quest the navigator shows "Turn-in: Anna done, Bert needs 2 more".
- [ ] Alone on an elite or group quest: a question offers a group search text to copy.
- [ ] Settings -> Group -> "Guild knowledge" on (two FQN players in a guild): spawn spots and respawn times of one show up for the other.
- [ ] /fqn journal: new zones, level-ups with time, close calls, deaths, finished chains and zones; fastest level and longest chain on top.
- [ ] A quest of a chain shows "Chapter 2 of 5: <chain>" in the navigator while travelling.
- [ ] Finishing a zone: "Zone master: <zone>, N quests in h:mm", with "New personal best!" when faster than your other characters.
- [ ] Settings -> Look -> Colour palette (red-green, blue-yellow, high contrast) changes the arrow colours; the look profile "Accessible" sets large text and strong contrast.
- [ ] /fqn export shows a settings text; /fqn import with that text on another character applies it (then /reload).

## Stage, plan pages and in-game hints

- [ ] Navigator title has a phase symbol (running, swords, turn-in mark, bag in a capital); travelling the distance reads "1822 yd · 22:41"; at a turn-in the chip reads "Turn in at <person>"; a timed quest shows a countdown chip; in a capital a status line names the errands. No separate card above the navigator.
- [ ] A kill or item for the shown quest makes the navigator card glow briefly; a finished objective shows a check mark.
- [ ] Settings -> Navigator window -> Zen mode: the navigator fades out after about 8 seconds without change and comes back on progress or when you point at it.
- [ ] Settings -> Look -> "Accent colour of the zone": ochre in the Barrens, green in Ashenvale; switched off the chosen accent returns.
- [ ] Main window -> Next -> Timeline: stops with clock times; dragging a stop (or right-click / Shift-click) changes the order and the navigator follows; "Automatic order again" resets it.
- [ ] Main window -> Next -> Cockpit: tiles can be dragged, removed by right-click and added with the buttons; the order is kept after /reload.
- [ ] World map: route stops show their clock time; with a flight on the way the flight is dashed.
- [ ] Tooltip of a quest mob: "FQN: counts for <quest> 3/8" (and the drop rate after some kills); of a quest item: "needed for ..." or "no quest needs this any more".
- [ ] Game quest log: the recommended quest has "#1", quests show XP per minute and "nearly done".
- [ ] Bags nearly full (4 free slots or fewer) with 3+ grey items while heading to a turn-in or a capital: one notice to sell them.
- [ ] Ctrl-click on the world map sets a waypoint; /fqn way 45 60 Camp too. With group sync: Alt-click (or /fqn ping) moves the arrow of the other FQN player to the meeting point.
- [ ] Main window -> History -> Heatmap: the map with brighter squares where you were long, red squares where nothing happened for 8+ minutes, with a tip.
- [ ] Log out with turn-ins waiting, log in after 15+ minutes: "Welcome back" card with the last zone, turn-ins and the next quest; "Continue" selects it.
- [ ] Main window -> Atlas -> What if: staying here against the best other zones with XP per hour, travel and time to the next level.
- [ ] Timed quest: large countdown on the card, red in the last two minutes. Escort quest: one reminder notice.
- [ ] Without Questie: after you were offered a quest somewhere (even declined), another character near that place sees "Offer nearby: <quest> (<person>)".
- [ ] A notice names today's challenge after login; finishing it gives a notice and a journal entry; /fqn challenge shows the progress.

## Calm hints, planning and checks (0.9.0)

- [ ] Hints never appear in combat or while standing at a turn-in; after combat a held hint comes (at most one every 90 seconds).
- [ ] Right-click a hint card: it closes, a notice says it will not come again; Settings, What is on lists it under the muted ones and a click brings it back.
- [ ] Crowded camp question shows "Don't ask again"; clicking it stops the question.
- [ ] What is on (Settings group, second tab, or /fqn active): new extras first, a click switches one off, it moves to the lower list.
- [ ] Two quests with targets in one camp: status line "Here 2 quests: N left (...)".
- [ ] Three quests ready: status line first names a nearby open quest, then the hearthstone wait, then "time to head back" (one hint).
- [ ] In a town with a far target: one hint about missing food, drink, ammunition, Ankh / Soul Shard / Flash Powder or rogue poison.
- [ ] After some questing, in town: bag forecast hint when the bags would be full within 30 minutes.
- [ ] In a group with FQN group sync: quest mob tooltip shows "Group still needs: Name 1/3".
- [ ] Twelve dots around the navigator and screen arrow fill with quest progress; full and green when ready to turn in.
- [ ] Mouse wheel over the quest title cycles through the shown quests; clicks on the card still work.
- [ ] Compact view: mouse over the navigator shows details, they fold shortly after leaving.
- [ ] Minimap status (if on): phase symbol and the open objective under the title.
- [ ] First login with 0.9.0 (existing player): news tour with four cards; Try it, Turn off and Done work; /fqn news shows it again.
- [ ] /fqn check features lists all steps without errors; /fqn check perf shows times and memory.
- [ ] Long turn-in names (e.g. Archdruid Hamuul Runetotem) stay inside the navigator next to the title.

## Leveling pace and next step (0.9.0)

- [ ] After some minutes of questing the progress line shows "Level N in ~X min · after K turn-ins" (marked rough at first); it follows quest progress.
- [ ] /fqn pace: share of kill and quest XP, XP per hour, minutes per quest, the forecast and the current instruction.
- [ ] Rested XP shortens the forecast; time in a city, on a flight or away does not count as questing.
- [ ] Quest givers with good quests nearby and free log slots: "Next step: accept N quests · <NPC>"; Guide me sets the arrow to the giver.
- [ ] A clearly better zone: "Next step: switch to <zone> · here ~A XP/h, there ~B XP/h · flight / ship"; another continent only with a large gain.
- [ ] Almost no open quests: "hardly any quests left · get new ones in <zone>".
- [ ] The instruction does not flicker (holds at least 30 seconds); with three ready turn-ins the return planner line comes first.
- [ ] Each instruction asks only once (card with Guide me); right-click on the card mutes it; settings Level forecast / Next step switch both off.

## Leveling helpers (after 0.9.0)

- [ ] Navi line in German ends with "Min" without a doubled dot when it is cut.
- [ ] A kill quest with many mobs left shortens the level forecast compared with a collect quest.
- [ ] Next step prefers quest givers where your open quests are and says so "(where N of your quests are)".
- [ ] Full log with good quests nearby: "abandon <grey quest> (hardly any XP)"; /fqn pace lists quests with hardly any XP.
- [ ] In a group with a fitting dungeon that clearly beats questing: "with your group: <dungeon> · ~A XP/h instead of ~B".
- [ ] /fqn tonight 90: quests that fit, XP and level afterwards, time left for new quests.
- [ ] After a break the recap shows the time split (questing, town, flight, dead, standing still) and one tip.

## Looking ahead (after 0.9.0)

- [ ] Before a zone switch: "finish <chain> first: N more steps, ~X XP – then <zone>" when a chain nearby ends in a big reward.
- [ ] Before a zone switch with 1–3 quests left here: "first N more quests here (~M min), then switch to …".
- [ ] Shortly before a level-up with several quests opening here: "stay here: in ~M min (level N) K quests open up".
- [ ] A quest whose reward is an upgrade ranks a little higher; its tooltip says "reward is an upgrade".
- [ ] /fqn weekgoal 50: a line with the minutes a day needed and whether that fits your usual play; a hint a minute after login; /fqn weekgoal off.
- [ ] On the way: "+N yd for <quest>" when another quest's target lies next to your way.
- [ ] Item drops and kills of quests that are not shown are learned as field spots too.
- [ ] Alone towards an elite target: "Elite at the target – risky alone. First: <quest>?" (only a line, no window).
- [ ] On a flight: "After landing: 1. … · 2. … · 3. …".
- [ ] In a group with FQN mates: one hint naming their quests you can accept here.
- [ ] The group leader picks a quest you have too: your navigator follows once, with a notice; you can pick another one.
- [ ] Next action key at a quest giver: accepts, continues, takes a reward without choice, picks the first quest in a gossip window; without a window it guides to the next step.
- [ ] Focus mode (off by default): the navigator shows only arrow, current objective and instruction.
- [ ] Mouse over the separate navigator: "Why:" with the numbers behind the next step; /fqn pace shows them too.

## Levelling as a journey

- [ ] Progress line: "time 12:10 / best 56:40" once a level has a best time; /fqn splits lists all levels.
- [ ] Level-up: a card with time (and split), quests, deaths, XP/h, zone; at trainer levels with known costs the money check.
- [ ] Screenshot at level-up (off by default): one screenshot shortly after the level-up.
- [ ] After some fights: /fqn pace shows "Your safe range: up to +N levels"; quests far above rank later once deaths pile up.
- [ ] Walk around a mountain once, then target something behind it: "Known way: ~N yd (straight N yd)"; running into a wall: "The straight way leads nowhere".
- [ ] Second character in a zone the first one walked: a faint ghost line on the world map (only with a target set).
- [ ] Mobs tagged by another player get no nameplate mark.
- [ ] Visit an inn, then /fqn until 20: plan message; near the end "Time to go: <inn> is ~N min away" and an arrow to it; at the inn: "Good place to log out" with rested bubbles.
- [ ] After 90 minutes without a break: a hint right after the next turn-in.
- [ ] Open the class trainer: /fqn pace shows the next trainer visit with its cost.
- [ ] Below level 40: riding savings line in /fqn pace (and every 5 levels); /fqn mount <gold> sets the price.
- [ ] /fqn route shows a code; on another character /fqn route <code> loads that order.
- [ ] Journal (/fqn journal): days at the top with zone, quests, levels and deaths.
- [ ] /fqn trend after some play this week (and last week); one tip of the day a few minutes after login.

## Toolkit: guides, safety, classic gaps, comfort, level cap

- [ ] Second character of the same faction, room in the log: status line "<alt> took next here: <quest>"; /fqn guide lists the next 10.
- [ ] /fqn guide import with a Guidelime text: steps in the status line, arrow to [G] points, quest steps select the quest; /fqn guide off.
- [ ] Without TomTom: /way 45 60 sets the arrow. With the TomTom stand-in switched on (and /reload): Questie's waypoint lands in FQN's arrow.
- [ ] Fight with 3+ enemies: "3 enemies on you"; at low health with 2+: escape line and (under 25 %) arrow back the way you came.
- [ ] Humanoid target under 25 %: "Target is about to flee".
- [ ] After a death: recap with hits, damage, biggest hit and school, plus a tip.
- [ ] After the trainer: "Old ranks on your action bars: …" for spells with an older rank on the bars.
- [ ] Weapon skill well below the cap (after it rose once): hint once per level and a line in /fqn pace.
- [ ] Unspent talent points: one hint per level.
- [ ] New mail near a mailbox you used before: status line; mail with items expiring in under 3 days: hint after login.
- [ ] Merchant (both settings on): grey items sold (max 12) and repaired, with chat lines; both off by default.
- [ ] Reward choice without an upgrade: the most valuable one glows, hint names vendor or auction price (Auctionator).
- [ ] Quest giver window: one line under it with XP, minutes at your pace, level warning and objective.
- [ ] Flight map with a suggested flight point: the next action key flies there.
- [ ] Streamer bar (off by default): movable, shows level time/best, quest and XP/h.
- [ ] With Titan Panel/ElvUI/Bazooka: a FQN entry with the forecast; click opens /fqn pace.
- [ ] Level 60: progress line shows gold per hour (and top reputation); from 55 /fqn pace names the next attunement step; /fqn attune lists all.

## Report pages in the main window

- [ ] Sidebar has "Progress" (Forecast, Tonight, Splits, Trend, Week) and "Goals" (Attunements, Guide, Reputation, Characters, Journal); every tab opens a page, not a text box.
- [ ] /fqn pace, /fqn tonight 90, /fqn attune, /fqn guide, /fqn alts and the others open the same pages; long pages scroll with the mouse wheel.
- [ ] Tonight: the 30 min to 3 h buttons recompute the plan; Forecast refreshes by itself every few seconds.
- [ ] Attunements: each one with a progress bar; "Show all steps" lists the chain; clicking a step sets the arrow to its quest giver (dungeon givers: the entrance); a quest in the log is selected instead.
- [ ] Guide: steps and the ghost guide's quests are clickable and lead there; "Use guide" and "Remove guide" buttons.
- [ ] "Copy as text" on every page gives the plain text; journal, city visit, level changes and the other reports also open as pages.
- [ ] World map FQN button menu: Forecast and Attunements entries.

## Companion: where is, class and dungeon quests, safety, story

- [ ] Quest reward window: the FQN pick has a round border on its icon and a small "FQN: upgrade" / "FQN: most value" tag, nothing stretched over the window; plate is not suggested to a warrior below 40, leather not to a mage.
- [ ] /fqn nearest inn (mail, flight, repair, bank, ...) sets the arrow to the nearest one of your faction; without a word the "Where is" page opens.
- [ ] Goals: "Class" lists class quests in the log and those you can take (click: arrow to the giver); "Dungeons" shows dungeons with quests, pick-ups, entrance and "post to group".
- [ ] Flight master with full bags, worn gear or hearthstone on cooldown: one "Before you fly" hint.
- [ ] Careful mode (off by default): escape way at half health, a warning on elite and much higher targets and once for elite/group quests.
- [ ] Target where you died before: the navigator says so.
- [ ] Voice navigation on: "Quest done" is spoken once when a quest becomes ready.
- [ ] Progress: "Today" first, every row opens its page. Story: Journal, Chapters (a card after leaving a zone), Records, Characters, Guild race (off by default; nothing sent until switched on).
- [ ] Hub: ">" goes forward again after "<"; /fqn tools after /reload opens the page you had open last; 8 tabs fit.

## Discovery: start items, failed quests, gathering, runs, gold, vendors, reputation

- [ ] /fqn check features runs every new page (Today, Where is, Class, Dungeons, Chapters, Records, Guild race, Gathering, Runs, Forecast, Attunements ...) without an error.
- [ ] An item in the bags that starts a quest: one hint; at a merchant: "Do not sell".
- [ ] A failed escort or timed quest: a card "To the quest giver" sets the arrow to the giver.
- [ ] Herbs or ore gathered: green/orange dots on the world map (also without a target); Goals > Gathering lists zones, a click leads to the most used spot.
- [ ] A dungeon run: on leaving a card with time, quests, blue items and deaths; a corpse run does not end the run; Story > Runs with best times.
- [ ] Today shows "~... per hour at level 11–20" after 10 minutes of play; selling at a merchant does not count.
- [ ] /fqn nearest food (drink, ammo, reagents, poison, bags, potions, trade goods); the supplies hint in town has "Nearest vendor".
- [ ] Reputation page: "Quests you can take for reputation" per faction; a click leads to the quest giver.
- [ ] Safety net escape way: the distance to the safe point is plausible when you crossed into another zone.

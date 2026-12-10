# Forever Quest Navigator 0.8.0

A navigator that shows the phase of your quest at a glance, planning pages for the next half hour, ways the addon learns from your play and many small hints in tooltips, the quest log and on the world map.

## Navigator

- **Phase symbol:** a symbol before the quest title shows whether you are on the way, at the target, at a turn-in or in a capital.
- **Turn-in:** the chip next to the title names the person ("Turn in at Sergeant Ulka").
- **Arrival clock:** the distance reads "1822 yd · 22:41".
- **Timed and escort quests:** a countdown chip, in warning colour in the last two minutes; escorts get a hint to stay close.
- **Capitals:** a status line names your errands there (trainer, bank, repair, …); `/fqn city` plans the visit.
- **Feedback:** the card glows briefly when an objective moves and shows a check mark when it is done.
- **Zen mode** (off by default): the navigator fades while nothing happens. **Zone colours** (off by default): the accent follows the landscape.

## Planning

- **Timeline (`/fqn timeline`):** the next 30 minutes as stops; drag to reorder, the route follows.
- **Cockpit (`/fqn cockpit`):** tiles for level goal, pace, XP, level, challenge and more; arrange them yourself.
- **What if (`/fqn whatif`):** what changes when you skip or add a quest.
- **Level goal (`/fqn levelgoal`)**, pace and drop rates, items in the bank.
- **World map:** the flight leg as a dashed line, arrival clock times under the route pins.

## Learning from your play

- **Learned ways:** routes you actually walk are preferred; **danger on the way** from deaths and elites; a **trail on the minimap**; optional voice navigation.
- **Journal (`/fqn journal`)**, chain chapters, zone master, **session heatmap (`/fqn heatmap`)**, **continue tomorrow** after a break, **daily challenges (`/fqn challenge`)**.
- **Learned quest givers:** a hint when a giver you met before is near.
- **Alternative route (`/fqn altroute`)** and guild knowledge (opt-in).

## Hints and tools

- **Tooltips:** quest mobs and items show which quest they count for (skipped in instances where names are hidden).
- **Quest log badges**, grey items to sell, turn-in readiness.
- **Waypoints (`/fqn way 45 60`)**, Ctrl-click on the world map; **group pings** (`/fqn ping`, Alt-click) for FQN mates.
- **Settings export and import** (`/fqn export`, `/fqn import`), colour palettes and an accessible profile, ring view, taskbar flash.

## Changed

- **Sounds are off by default** and once for existing players; switch them on in the settings. Voice tones need them too.
- **The group search question for hard quests is off by default** and never appears for a quest that only needs turning in.

## Manual checks

Not yet checked in the real client: all features listed above. The tooltip fix for instances was made after a problem report from the real client and is not yet confirmed there.

# Local validation — 0.4.0

2026-11-29:

- 330 Lua 5.1 tests passed (Lupa runtime via `.local/tools/lua5.1.cmd`), including new checks for the Options fix (no custom initializers in the game's Options), item cooldowns, the smart key, chains, map badges (filter, difficulty colour, route mark, left/right click), the group section and sharing, milestones, XP buckets, dungeon entrances, coach marks, colour-blind and accent colours, larger controls, the Questie tracker and TomTom integrations, arrival time, bag and hearthstone hints, leftover quest items, today's forecast, group mates, the riding view and the minimap status.
- 24 Python tests passed.
- Six offline regression fixtures passed unchanged.
- Release input validation passed for all seven languages: no missing or unknown keys, placeholders in the same order as English, identical escape codes.
- luacheck (global variables) runs in CI; the configuration lists the new globals (IsControlKeyDown, GetMaxPlayerLevel, GetQuestLogIndexByID, GetQuestLogPushable, IsResting, QuestLogPushQuest, SelectQuestLogEntry, TomTom, GetItemInfoInstant, GameFontHighlightSmall).
- Performance review of the new code: group mate distances no longer use the marker world-position cache (it would have grown with every position); the world map badge layer skips unchanged passes and is measured as `atlas:map` in `/fqn perf`.
- Installed into the local game folder with `scripts/install.py` (all files verified by SHA-256).

Real client (reported by the user): see acceptance-0.4.0.md; open checks: see curseforge-changelog-0.4.0.md.

# Local validation — 0.8.0

2026-12-10:

- 408 Lua 5.1 tests passed (Lupa runtime via `.local/tools/lua5.1.cmd`), including learned ways, city visit, level goal, journal, settings export, the stage in the navigator, timeline, cockpit, heatmap, what-if, tooltips with secret names, log badges, grey items, pings and waypoints, resume, timed quests, challenges, opt-in sounds and the opt-in group search question.
- 29 Python tests passed.
- Six offline regression fixtures passed unchanged.
- Release input validation passed for all seven languages.
- luacheck (global variables) runs in CI.
- Installed into the local game folder with `scripts/install.py` (all files verified by SHA-256).

Real client: see acceptance-0.8.0.md; open checks: see curseforge-changelog-0.8.0.md.

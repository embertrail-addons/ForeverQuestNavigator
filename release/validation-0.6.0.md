# Local validation — 0.6.0

2026-12-07:

- 373 Lua 5.1 tests passed (Lupa runtime via `.local/tools/lua5.1.cmd`), including the route planner (direct, flight, hearthstone, learned times), group help (mate quests, tips, share request), the navi wiring with a mocked map and flight, the zone detail layout and the UI self-test.
- 29 Python tests passed.
- Six offline regression fixtures passed unchanged.
- Release input validation passed for all seven languages.
- luacheck (global variables) runs in CI.
- Installed into the local game folder with `scripts/install.py` (all files verified by SHA-256).

Real client (reported by the user): see acceptance-0.6.0.md; open checks: see curseforge-changelog-0.6.0.md.

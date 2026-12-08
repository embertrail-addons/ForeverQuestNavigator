# Local validation — 0.7.0

2026-12-08:

- 390 Lua 5.1 tests passed (Lupa runtime via `.local/tools/lua5.1.cmd`), including objective progress and combat objectives, spawn memory, respawn learning, crowd check, time plan, hearthstone and gathering hints, group route and waiting, the landing and take-off suggestion with a mocked flight map, arrow styles, quiet views, the edge bar and the problem report.
- 29 Python tests passed.
- Six offline regression fixtures passed unchanged.
- Release input validation passed for all seven languages.
- luacheck (global variables) runs in CI.
- Installed into the local game folder with `scripts/install.py` (all files verified by SHA-256).

Real client (reported by the user): see acceptance-0.7.0.md; open checks: see curseforge-changelog-0.7.0.md.

# Local validation — 0.11.0

2026-12-14:

- 438 Lua 5.1 tests passed (Lupa runtime via `.local/tools/lua5.1.cmd`), including quest start items, failed quests, gathering spots and the map dots, dungeon runs, gold per hour, vendors in "where is", the reputation plan and page, the tracker rebuild signature, the navigator layout on arrival and the news tour.
- 32 Python tests passed, including the secret-value audit.
- Six offline regression fixtures passed unchanged.
- Release input validation passed for all seven languages.
- luacheck (global variables) runs in CI.
- Installed into the local game folder with `scripts/install.py` (all files verified by SHA-256).

Real client: see acceptance-0.11.0.md; open checks: see curseforge-changelog-0.11.0.md.

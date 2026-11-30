# Local validation — 0.5.1

2026-11-30:

- 342 Lua 5.1 tests passed (Lupa runtime via `.local/tools/lua5.1.cmd`), including checks for capital cities, zone start levels and the safe world map.
- 29 Python tests passed, including the new check that no text uses glyphs the game fonts lack (arrows, check marks).
- Six offline regression fixtures passed unchanged.
- Release input validation passed for all seven languages.
- luacheck (global variables) runs in CI.
- Installed into the local game folder with `scripts/install.py` (all files verified by SHA-256).

Real client (reported by the user): see acceptance-0.5.1.md; open checks: see curseforge-changelog-0.5.1.md.

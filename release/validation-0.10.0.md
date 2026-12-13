# Local validation — 0.10.0

2026-12-13:

- 431 Lua 5.1 tests passed (Lupa runtime via `.local/tools/lua5.1.cmd`), including report pages, attunement chains, the toolkit (guides, safety net, death recap, classic gaps, merchant comfort, reward value, level cap), the reward glow and armor check, "where is", pre-flight, careful mode, chapters, records, guild race, the Today page, class and dungeon quest pages, voice "quest done", the news tour and hub back/forward.
- 32 Python tests passed, including the secret-value audit.
- Six offline regression fixtures passed unchanged.
- Release input validation passed for all seven languages.
- luacheck (global variables) runs in CI.
- Installed into the local game folder with `scripts/install.py` (all files verified by SHA-256).

Real client: see acceptance-0.10.0.md; open checks: see curseforge-changelog-0.10.0.md.

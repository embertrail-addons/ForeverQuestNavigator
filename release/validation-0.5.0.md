# Local validation — 0.5.0

2026-11-30:

- 342 Lua 5.1 tests passed (Lupa runtime via `.local/tools/lua5.1.cmd`), including new checks for zone advice (pickup verdicts, zone value, switch threshold, first stop), zone facts (ranges, factions, new Forever zones by English and German name, dungeons by level), the Where next and Dungeons pages, safe world map opening, secret client values (player numbers and unit data), the scheduler, the refresh pipeline, notices, the Next up dashboard, quest help, rested XP, danger, reputation, zone goals and the comfort helpers.
- 28 Python tests passed, including new static checks: no Bootstrap locals in installed modules, unit APIs only through Core/Client.lua, every navigator state field listed in Core/StateSchema.lua, every text key used.
- Six offline regression fixtures passed unchanged; time budgets for the new hot paths hold (zone advice over 60 zones about 0.6 ms).
- Release input validation passed for all seven languages: no missing or unknown keys, placeholders in the same order as English, identical escape codes.
- luacheck (global variables) runs in CI; the configuration lists the new globals.
- Installed into the local game folder with `scripts/install.py` (all files verified by SHA-256).

Real client (reported by the user): see acceptance-0.5.0.md; open checks: see curseforge-changelog-0.5.0.md.

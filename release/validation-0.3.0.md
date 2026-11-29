# Local validation — 0.3.0

2026-11-29:

- 326 Lua 5.1 tests passed (Lupa runtime via `.local/tools/lua5.1.cmd`), including new checks for the design kit (framed buttons, chips, tiles, sections), the "Next up" page (sections, detail, icons, progress, mini map, rewards, note, keys), notice cards, sidebar search, window size steps, theme swatches, the zone atlas (availability, chains, level plan, finished zones, quest givers, step-wise build, filters, page), "Your adjustments", the help page and the tidied guided navigator.
- 24 Python tests passed.
- Six offline regression fixtures passed unchanged.
- Release input validation passed for all seven languages: no missing or unknown keys, placeholders in the same order as English, identical escape codes.
- luacheck (global variables) runs in CI; the configuration lists the new globals (IsControlKeyDown, GetMaxPlayerLevel).
- Installed into the local game folder with `scripts/install.py` (all files verified by SHA-256).

Real client (reported by the user): the guided navigator after the redesign; open checks: see curseforge-changelog-0.3.0.md.

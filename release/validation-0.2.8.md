# Local validation — 0.2.8

2026-11-28:

- 319 Lua 5.1 tests passed (Lupa runtime via `.local/tools/lua5.1.cmd`), including new checks: a usable bag item listed by Questie is offered, items without a use effect or not in the bags are not, candidate items are looked up once per quest, the quest-log item wins when present, bag items use the item cooldown, no bare item number before the name is loaded, and the mark window shows the item only next to mobs to mark.
- 24 Python tests passed.
- Six offline regression fixtures passed unchanged.
- Release input validation passed with matching English/German translation keys.
- luacheck (global variables) runs in CI; the configuration lists the new globals.
- Installed into the local game folder with `scripts/install.py` (all files verified by SHA-256).

Real client (reported by the user): the item button appears for "Stecht sie"; open check: see curseforge-changelog-0.2.8.md.

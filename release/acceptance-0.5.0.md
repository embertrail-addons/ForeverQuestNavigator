# Regular release authorization — 0.5.0

- [x] On 2026-11-30 the user played the development builds in the real client and reported problems, all of which were fixed: Lua errors from secret values (arrival time, inside a dungeon group) and a world map error from the Zones page. The user also looked at the dungeon and "where next" text windows, which were then replaced by pages. The remaining checklist items were not reported; they stay listed as open in curseforge-changelog-0.5.0.md.
- [x] On 2026-11-30 the user explicitly requested publication ("Version veröffentlichen").
- [x] Publish as a regular Release only. No alpha, beta or release-candidate publication.
- [x] Automated validation passed (see validation-0.5.0.md).

This records publication authorization, not a claim that unreported in-game tests passed. The tag is pushed only after the main-branch workflow including luacheck has passed.

Publish unused regular tag v0.5.0 through the configured Actions workflow to CurseForge project 1812992. Use only the Embertrail Addons noreply Git identity. Inspect ambiguous uploads before retrying.

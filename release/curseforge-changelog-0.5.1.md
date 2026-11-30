# Forever Quest Navigator 0.5.1

Display fixes found on screenshots of 0.5.0.

## Fixes

- **Empty boxes instead of arrows:** the arrow in texts such as the level plan ("Your way to level 6: Durotar (17) › Tirisfal (15) › Mulgore (16)"), "Key Bindings › AddOns" and the update notes is a character the game fonts lack. All texts use the single angle quote now; a test keeps such characters out.
- **Zone level ranges:** the Zones list showed the span of a zone's quest levels, so one high-level quest turned Mulgore into "2-60". Zones now show their own level range (Mulgore 1-10, Tanaris 40-50); capital cities (Orgrimmar, Thunder Bluff, Undercity, Stormwind, Ironforge, Darnassus) read as capital city.
- **Row level:** the level at the start of a zone row is where the zone starts (Tanaris 40, not its lowest quest 38); dungeons show their recommended level, also on Where next.

## Manual checks

Confirmed in the real client by the user: the arrow fix and the zone ranges (screenshot of the Zones page after the fix).

Not yet checked in the real client: capital cities as capital city and the row levels.

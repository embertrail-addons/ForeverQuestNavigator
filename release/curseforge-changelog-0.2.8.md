# Forever Quest Navigator 0.2.8

Five new languages, clearer display of mobs that count for two quests, and quest items you have to use. Existing settings are kept.

## New languages

- **French, Spanish, Italian, Portuguese and Russian:** all interface texts are translated. With the language setting on automatic, FQN follows the game language (Mexican Spanish and European Portuguese clients get Spanish and Portuguese). The language can also be chosen in the settings.
- **Russian only on Russian clients:** the default fonts of other clients lack Cyrillic letters, so Russian is offered only when the game itself runs in Russian.
- The in-game update notes for this version are translated too.

## One mob, two quests

When the mobs of the active quest also count for another open quest – for example kill murlocs and collect murloc eyes – FQN now shows both, each with kind and progress:

- **Mark targets window:** the row shows what the mob brings for the active quest ("Kill 4/10"), and a blue line below it what it brings for the other one ("» Murloc Eyes · Drop 3/8"). This replaces the small "+1".
- **Nameplate:** "4/10 · 3/8", the other quest's progress in blue.
- **Navigator:** "Also: Murloc Eyes · Drop 3/8" in blue directly under the matching objective, instead of a note at the end of the hint text.
- **When the active quest no longer needs the mob** (kills 10/10, eyes still 3/8), the mob stays marked for the other quest as long as the navigator still shows the same quest. If the navigator moves on to an unrelated quest, only that quest's targets are shown, as before.

## Quest item button

- **Also for Classic quests:** FQN used to show an item button only for items the game links to the quest in the quest log, which Classic quests rarely do. Now items that Questie lists for the quest (handed out or required) are offered too – when they are in your bags and have a "Use:" effect. Collected objective items without a use effect are not shown.
- The button in the navigator shows icon, count, range and cooldown; a click uses the item like from the bag. Item data is looked up once per quest.
- **Name instead of a number:** while the game has not loaded an item yet, "Quest item" is shown; the real name follows as soon as it is available.
- **Mark targets window:** the item appears there only when the active quest has mobs to mark, separated from the targets by a thin line. That button stays usable in combat, while the navigator hides its item button during combat.

## Manual checks

Confirmed in the real client by the user: the item button appears for a quest with a usable bag item ("Stecht sie"), and the result "looks good".

Confirmed in the real client by the user: the thin line between the item and the targets in the Mark targets window ("Gefällt mir sehr").

Not yet checked in the real client: the name display once the item has loaded, the new languages, and the display of mobs that count for two quests.

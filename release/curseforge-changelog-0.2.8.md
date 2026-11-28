# Forever Quest Navigator 0.2.8

Quest items you have to use. Existing settings are kept.

## Quest item button

- **Also for Classic quests:** FQN used to show an item button only for items the game links to the quest in the quest log, which Classic quests rarely do. Now items that Questie lists for the quest (handed out or required) are offered too – when they are in your bags and have a "Use:" effect. Collected objective items without a use effect are not shown.
- The button in the navigator shows icon, count, range and cooldown; a click uses the item like from the bag. Item data is looked up once per quest.
- **Name instead of a number:** while the game has not loaded an item yet, "Quest item" is shown; the real name follows as soon as it is available.
- **Mark targets window:** the item appears there only when the active quest has mobs to mark, separated from the targets by a thin line. That button stays usable in combat, while the navigator hides its item button during combat.

## Manual checks

Confirmed in the real client by the user: the item button appears for a quest with a usable bag item ("Stecht sie"), and the result "looks good".

Not yet checked in the real client: the name display once the item has loaded.

# Forever Quest Navigator 0.7.0

The right objective at the right time, field notes that learn from your play, quest suggestions when you fly elsewhere and new looks for the arrow and navigator.

## Objectives

- **Progress decides:** with several kill objectives (for example 5 grunts and 5 hunters), the objective you just made progress on becomes the current one instead of a farther one.
- **In combat:** all open objectives stay visible while you fight.
- **Objective cards:** each objective with an icon for its kind (monster, item, object, event) and its distance.

## Field notes

- **Spawn memory:** spots where you made progress are remembered (for all characters) and preferred next time ("Seen here before").
- **Respawn times:** learned from what you see; the navigator counts down until a named quest mob is back.
- **Crowded camps:** with several other players at the objective and no progress, FQN offers another known area.
- **Time plan (`/fqn time 30`):** a tour that fits your time, with a reminder to turn in and log out at an inn near the end; `/fqn time off` stops it.
- **Hints:** bind your hearthstone where you quest now; turn on Find Minerals or Find Herbs when you know them.

## Flights

- **Suggestion at take-off:** fly to another zone than the suggested quest's (for example Tanaris instead of the Barrens) and FQN suggests the best quest there right at take-off; the flight view shows it. Without a known destination the suggestion comes after landing. Your own choice, a tour or an outing always wins.

## Group

- **Group route (`/fqn grouproute`, Group page):** shared quests in walking order as a tour, offered to your FQN mates.
- **Waiting:** the navigator says when a mate is dead, on a flight or far behind.

## Looks and settings

- **Arrow styles:** classic, compass with ring or bold needle; colours by situation (on the way, at the target, flight master).
- **Quiet views:** how much the navigator shows in combat, while riding, on flights and in instances, each with its own setting.
- **Edge bar:** one line at the top edge of the screen instead of the navigator window.

## Problem report

- `/fqn problem` lists only errors of the current version, plus the situation and other loaded addons; `/fqn problem clear` empties the error log. The first FQN error of a session points to `/fqn problem` once.
- `/fqn check ui` no longer lists dungeons and raids as zones without a world map image.

## Manual checks

Confirmed in the real client by the user: `/fqn check ui` ran through all 132 views without errors.

Not yet checked in the real client: the objective choice after progress and in combat, spawn memory, respawn countdown, crowded camps, the time plan, hearthstone and gathering hints, the suggestion at take-off and after landing, the group route and waiting hints (need a group), arrow styles and colours, quiet views and the edge bar.

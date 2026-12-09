# Characters

Every named person (the player, lords, caravan masters, later companions) is a `Hero`
(`src/sim/characters/hero.gd`) with a character sheet. The rules live in
`data/characters/rules.json`, read by `CharacterRules`. The layout copies Mount & Blade:
Warband's as a starting point; the names and numbers are ours and meant to change.

## The sheet

- **Attributes**: strength, agility, intelligence, charisma. Everyone starts at 4, with 4
  points to spend. Each point of intelligence also gives a skill point, each point of agility
  5 proficiency points, each point of strength a hit point.
- **Skills**: 24 of them, from 0 to 10, each tied to an attribute and capped at a third of it
  (9 strength allows toughness 3). Each skill is *personal* (only its owner), *party* (a party
  uses its best hero at it) or *leader* (only the party's leader counts).
- **Weapon proficiencies**: one-handed, two-handed, polearms, bows, slings, throwing. Start at
  15; capped at 60 + 40 per level of weapon mastery. A point buys 4 while low, fewer as they
  grow; `practice()` raises them by use (for battles, later).
- **Levels**: experience to reach level L is 600 × (L−1)^2.1. Each level brings 1 attribute,
  1 skill and 10 proficiency points.
- **Derived**: hit points 35 + strength + 2 × toughness; party size 10 + charisma +
  5 × leadership + 1 per 100 renown.

## What the skills already do

| Skill | Effect now |
| --- | --- |
| Wayfinding (party) | +3% speed on the map per level, for caravans, ships and the player |
| Logistics (party) | +6% carrying capacity per level for caravans and ships |
| Leadership (leader) | party size limit (shown; not enforced until recruiting exists) |
| Toughness | +2 hit points per level |
| Weapon mastery | proficiency cap |

The others are on the sheet with what they will do, waiting for the systems they belong to
(battles, recruiting, prisoners, sieges, player trading).

## Generated characters

`Hero.generate(rng, units, id, culture, role)` makes a character of a role (trader, warrior,
lord, scout, healer). It picks a level from the role's range and grows up to it level by level,
spending points along the role's build like a player would: when a wanted skill is at its cap,
it raises that skill's attribute first. Caravan masters are traders.

## In the game

Press **C** (or the Character button) for your character sheet: rename yourself and spend
points with the + buttons; hover a line to see what it does. For testing,
`--xp=N` gives the player experience and `--sheet` opens the sheet.


## Where characters are

Every living character is always in exactly one group (`Hero.group_id`; `WorldSim.place`
moves them): a settlement's group (its garrison, and the households of the people living
there), a caravan, an army, a band. In a group, `heroes` lead and fight; the `household`
(family, owned people, passengers such as a merchant's son you escort) travels and eats with
it but neither leads nor fights. A lord's kin live at his seat; his owned partners travel
with him. When a group is destroyed, its characters make their way to the nearest
settlement; refugees and settlers bring theirs to their new home. The map lists who lives
in a settlement and who travels with a group; the party screen, who travels with you.

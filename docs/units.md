# Units

Every group (garrison, levy, caravan, ship's crew, warband, the player's band)
holds soldiers and equipment (`Group`, `UnitDB`, rules in `data/units/troops.json`).

## Soldiers

A unit is a people, a type, shield or not, and a rank, written
`culture/type/shield/rank`: `irami/mounted_spearman/shield/novice` is a
"novice Irami mounted spearman with shield".

Three types: **fighter** (melee weapons), **spearman** (polearms), **archer** (ranged
weapons), and their mounted variants. Ranks: novice, trained, seasoned, veteran, elite.
Soldiers learn only in battle: every man still standing gains 30 × enemy men fallen / his
side's men at the start (`xp` in data/battle/battle.json); when a stack has banked enough (60, 120, 240, 480 per man) men go up a
rank, one at a time. **A rank changes nothing about equipment**: promoted men take their own
equipment with them.

## Equipment

Each stack of soldiers holds its own equipment (`Group.gear`); the group also has a spare
inventory (`Group.items`).

- **Giving to a stack** (`Group.give()`, the Give button on the party screen): an item from
  the inventory goes to that stack, if it can use it: its type's weapons (fighters melee,
  spearmen polearms, archers ranged), armour, a shield if shielded, a horse if mounted.
- A stack always **uses the best it holds**, one piece per man and slot; whatever it no longer
  needs goes back to the inventory.
- **Horses and shields**: a man given a horse from the inventory becomes the mounted variant
  of his type, a man given a shield the shielded variant (`give_horses()`, `give_shields()`,
  the ± buttons). Taking them away returns them to the inventory.
- **Equip all** (`Group.equip_all()`): all weapons and armour of the group are pooled and
  handed out again, the best to the highest ranks first. Horses and shields stay where they
  are.
- Men without a weapon or armour fight without.

When a group is raised (`UnitDB.raise_into()`, templates in `troops.json`), each man comes
with one weapon of his type, one armour, a shield if shielded and a horse if mounted, all in
the default gear ("default_gear": standard copper) for now.

## Weapons and armour

Each piece is a kind, a material and a quality (`data/units/equipment.json`):

| | Tier 1 | 2 | 3 | 4 | 5 |
| --- | --- | --- | --- | --- | --- |
| Melee | stone | copper | bronze | iron | steel |
| Polearm | bone-tipped | copper | bronze | iron | steel |
| Ranged | flint-tipped | copper-tipped | bronze-tipped | iron-tipped | steel-tipped |
| Light armour | hide coat | quilted linen | hardened leather | bronze-studded leather | iron-scaled leather |
| Heavy armour | rawhide lamellar | copper scale | bronze plate | iron mail | steel lamellar |

Qualities: crude, standard, good, exceptional. **Power sums** (material 3/5/7/9/11 for
weapons and heavy armour, 1–5 for light armour; quality +0/+1/+2/+4) and **price multiplies**
(material price × 0.5/1/2.2/6). An exceptional steel sword: power 15, 1,080 silver.
The horse and the shield are plain items (`items.json`).

## Numbers

- **Strength** of one soldier: (attack + defence) × hit points, scaled by rank (×1 to ×2.3)
  and horse (×1.4). Attack is the power of the weapon he uses, defence that of his armour
  and shield.
- **Wage** per day: 1 silver, ×1 to ×4.5 by rank, ×2 mounted.
- **Map speed**: horses speed a band (×1.15); a group goes at its slowest soldier's pace.

## Who has whom

- **Every settlement** calls a levy in war: a tenth of its people, thrown a crude club or a
  bone-tipped spear and a quilted gambeson, in low spirits (morale 25). The survivors go home
  after the fight; the fallen and the captured are people lost. **Towns and castles** also
  keep a garrison of trained soldiers under a captain: base + people/per_people, times their
  defences (population.json "garrison"), refilling 5% of the gap a day.
- **Caravans** hire 9–15 guards, a few mounted; **ships** 6–11 crew.
- **The player** starts with 6 novices. Press **P** for the party screen; wages are paid at
  midnight.
- When raising, peoples that cannot field heavy armour (Reindeer clans, Ndari) get light
  armour instead, and steppe peoples put a share of their men on horses (Ulus 85%, Vagari
  50%, Reindeer 20%).


## Quality

A man's strength (the sum of his type, weapon, armour, shield, rank and horse) is raised to
the power 1.3 around a reference of 10 (troops.json "quality"), so quality beats numbers:
100 elite riders in exceptional steel break 1000 levies and lose about 4% of their men
(tests/test_quality.gd).

## Army size

How many men a band may lead (upkeep.json "army_size"): the leader's party limit (base,
Charisma, Leadership, renown) × (1 + 15% per kind of food carried, at least 5 units of it) ×
pay rate^0.8 × (1 + 10% per battle won in a row, up to 10). A Leadership 8 commander with six
kinds of food, double pay and ten victories leads about eleven times what a plain one does.

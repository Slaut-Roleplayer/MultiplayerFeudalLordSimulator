# Units

Every group (garrison, village militia, caravan, ship's crew, warband, the player's band)
holds soldiers and equipment (`Group`, `UnitDB`, rules in `data/units/troops.json`).

## Soldiers

Three types: **fighter** (melee weapons), **spearman** (polearms), **archer** (ranged
weapons), and their mounted variants. Soldiers are grouped by type and rank, written
`type/rank`: `spearman/novice`, `mounted_archer/veteran`.

Ranks: novice, trained, seasoned, veteran, elite. Every group drills each day (0.5 experience
per man, plus 0.6 per level of the best Drill among its heroes); when a stack has banked
enough (60, 120, 240, 480 per man) men go up a rank, one at a time. **A rank changes nothing
about equipment.**

## Equipment

A group's equipment is its inventory (`Group.items`: weapons, armour, horses). Soldiers use
what suits their type (`Group.equipment()`):

- each type takes the **best weapons of its kind**, one per man: fighters melee weapons,
  spearmen polearms, archers ranged weapons;
- everyone takes the **best armour**, one per man;
- higher ranks are served first;
- whatever is left over stays in the inventory, as spare. Men without a weapon or armour
  fight without.

Putting better weapons in the inventory is how soldiers are given them. A soldier can be
**given a horse** from the inventory (`Group.give_horses()`, the + horse button on the party
screen): he becomes the mounted variant of his type. Taking him off it returns the horse.

When a group is raised (`UnitDB.raise_into()`, templates in `troops.json`), each man brings
one weapon of his type, one armour and, if mounted, a horse, all in the default gear
("default_gear": standard copper) for now.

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
The horse is a plain item (`items.json`).

## Numbers

- **Strength** of one soldier: (attack + defence) × hit points, scaled by rank (×1 to ×2.3)
  and horse (×1.4). Attack is the power of the weapon he uses, defence that of his armour.
- **Wage** per day: 1 silver, ×1 to ×4.5 by rank, ×2 mounted.
- **Map speed**: horses speed a band (×1.15); a group goes at its slowest soldier's pace.

## Who has whom

- **Towns and castles** keep a garrison under a captain: 30 + population/400 in towns,
  25 + population/150 in castles, scaled by their defences. **Villages** keep a militia,
  population/150 men.
- **Caravans** hire 9–15 guards, a few mounted; **ships** 6–11 crew.
- **The player** starts with 6 novices. Press **P** for the party screen; wages are paid and
  the men drill at midnight.
- When raising, peoples that cannot field heavy armour (Reindeer clans, Ndari) get light
  armour instead, and steppe peoples put a share of their men on horses (Ulus 85%, Vagari
  50%, Reindeer 20%).

# Units

Every group (garrison, village militia, caravan, ship's crew, warband, the player's band)
holds soldiers as `troops`: unit key -> count. A unit is not an entry in a list but a
combination, written as a key (`UnitDB`, rules in `data/units/troops.json`):

    culture/weapon/weapon material/weapon quality/shield/armour/armour material/armour quality/mount/experience
    irami/polearm/2/1/shield/heavy/3/1/mounted/novice
      -> "novice Irami mounted heavy spearman": standard bronze spear, standard iron mail,
         wicker shield, riding horse

## Weapons and armour

Each piece is a kind, a form, a material and a quality (`data/units/equipment.json`):

| | Tier 1 | 2 | 3 | 4 | 5 |
| --- | --- | --- | --- | --- | --- |
| Melee (sword, axe, mace, sabre…) | stone / wood | copper | bronze | iron | steel |
| Polearm (spear, pike, halberd, lance) | bone-tipped | copper | bronze | iron | steel |
| Ranged (bow, sling, javelins, crossbow) | flint-tipped | copper | bronze | iron | steel |
| Light armour | hide coat | quilted linen | hardened leather | bronze-studded leather | iron-scaled leather |
| Heavy armour (with helmet) | rawhide lamellar | copper scale | bronze plate | iron mail | steel lamellar |

Qualities: crude, standard, good, exceptional. **Power sums** (material 3/5/7/9/11 for
weapons and heavy armour, 1–5 for light armour; quality +0/+1/+2/+4) and **price multiplies**
(material price × 0.5/1/2.2/6). An exceptional steel sword: power 15, 1,080 silver; a crude
bronze spear: power 7, 18 silver. Forms are flavour (a people's swordsmen carry swords, its
axemen axes); a tier-1 sword is a club. Shields and mounts are plain items (`items.json`).

Light and heavy armour are two lines, not steps: heavy protects more, but slows a band on the
map (×0.93) and costs a little upkeep (wages ×1.2). `regeared(key, changes)` gives the same
soldier with other gear, `regear_cost(from, to)` what the new pieces cost.

## The rest of the key

- **Name**: experience, the people's adjective, "mounted", armour, then the noun of the
  weapon's form (spearman, pikeman, swordsman, axeman, archer, slinger, crossbowman…); peoples
  may override (Thalassian hoplites and peltasts).
- **Strength** (attack + defence) × hit points: attack is the weapon's power, defence the
  armour's plus the shield's; scaled by experience (×1 to ×2.3) and horse (×1.4).
- **Wage** per day: 1 silver, ×1 to ×4.5 by experience, ×2 mounted, ×1.2 heavy. Gear is
  bought once, its worth shown on the party screen.
- **Raised soldiers' gear** follows their experience and their people's [plain, usual, best]
  materials (Reindeer clans bone to bronze, Thalassoi bronze to iron, Tianxia and Varnai up to
  steel): novices get the plain material in crude or standard quality, elites the best in good
  or exceptional. Armour lags a tier behind weapons below veteran.
- Peoples that cannot field heavy armour (Reindeer clans, Ndari) raise light soldiers instead;
  steppe peoples put a share of their foot on horses (Ulus 85%, Vagari 50%, Reindeer 20%).

## Experience

Each stack banks experience; when it covers the step to the next level (60, 120, 240, 480
per man), men are promoted one at a time. Every group drills each day: 0.5 experience per
man, plus 0.6 per level of the best Drill among its heroes.

## Who has whom

Groups are raised from templates (`troops.json` "templates"): peasants, militia, caravan
guard, garrison, crew, warband.

- **Towns and castles** keep a garrison under a captain (a generated warrior hero):
  30 + population/400 in towns, 25 + population/150 in castles, scaled by their defences.
- **Villages** keep a militia of novices, population/150 men.
- **Caravans** hire 9–15 trained guards, a few of them mounted; **ships** 6–11 crew.
- **The player** starts with 6 novice peasants. Press **P** for the party screen; wages are
  paid and the men drill at midnight.

Not yet: hiring and upgrading equipment (gear value is known), garrisons being paid, battles.

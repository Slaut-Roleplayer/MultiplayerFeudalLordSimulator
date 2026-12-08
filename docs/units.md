# Units

Every group (garrison, village militia, caravan, ship's crew, warband, the player's band)
holds soldiers as `troops`: unit key -> count. A unit is not an entry in a list but a
combination, written as a key (`UnitDB`, rules in `data/units/troops.json`):

    culture/weapon/weapon material/weapon quality/shield/armour/armour material/armour quality/mount/experience
    irami/polearm/2/1/shield/heavy/3/1/mounted/novice
      -> "novice Irami mounted heavy spearman": standard bronze spear, standard iron mail,
         wicker shield, riding horse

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
Shields and mounts are plain items (`items.json`), one of each per people.

How soldiers get their gear is not decided yet: everyone raised carries the default gear in
`troops.json` ("default_gear": standard copper weapon and armour).

## The rest of the key

- **Name**: experience, the people's adjective, "mounted", armour, then a noun for weapon and
  shield: spearman (polearm + shield), pikeman (polearm), swordsman (melee + shield),
  two-hander (melee), archer (ranged), skirmisher (ranged + shield); peoples may override
  (Thalassian hoplites and peltasts, Torc slingers, Tianxia crossbowmen…).
- **Strength** (attack + defence) × hit points: attack is the weapon's power, defence the
  armour's plus the shield's; scaled by experience (×1 to ×2.3) and horse (×1.4).
- **Wage** per day: 1 silver, ×1 to ×4.5 by experience, ×2 mounted. The party screen shows
  what each soldier's gear is worth.
- **Map speed**: horses speed a band (×1.15); a group goes at its slowest soldier's pace.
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

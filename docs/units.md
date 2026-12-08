# Units

Every group (garrison, village militia, caravan, ship's crew, warband, the player's band)
holds soldiers as `troops`: unit key -> count. A unit is not an entry in a list but a
combination of six things, written as a key (`UnitDB`, rules in `data/units/troops.json`):

    culture/weapon/shield/armour/mount/experience
    irami/polearm/shield/heavy/mounted/novice   ->   "novice Irami mounted heavy spearman"

| Part | Values |
| --- | --- |
| culture | the ten peoples |
| weapon | polearm, melee, ranged |
| shield | shield, noshield |
| armour | light, heavy |
| mount | foot, mounted |
| experience | novice, trained, seasoned, veteran, elite |

That makes 1,200 kinds of soldier, all valid. Everything else follows from the key:

- **Name**: experience, the people's adjective, "mounted", armour, then a noun for weapon and
  shield: spearman (polearm + shield), pikeman (polearm), swordsman (melee + shield),
  two-hander (melee), archer (ranged), skirmisher (ranged + shield). Peoples override some:
  Thalassian hoplites and peltasts, Tianxia halberdiers and crossbowmen, Torc slingers,
  Varangar axemen, Ulus sabremen, Reindeer-clan hunters.
- **Strength** (attack + defence) × hit points, scaled by experience (×1 to ×2.3) and horse
  (×1.4). Weapons add attack, shields and armour defence.
- **Wage** per day: 1 silver, ×1 to ×4.5 by experience, ×1.7 heavy, ×2 mounted.
- **Map speed**: heavy armour slows a band (×0.93), horses speed it (×1.15). A group goes at
  its slowest soldier's pace.
- **Gear** from the people's table: plain kit up to trained, better kit from seasoned on.
  Peoples that cannot field heavy armour (Reindeer clans, Ndari) raise light soldiers instead;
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

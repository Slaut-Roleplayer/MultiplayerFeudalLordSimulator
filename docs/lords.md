# Lords and bandits

Rules in `data/lords/lords.json` and `data/lords/bandits.json`; code in
`src/sim/world/lords.gd`, `src/sim/world/hostile.gd` and `src/sim/ai/warband_ai.gd`.

## Who holds what

Every town and castle has a lord, who also holds the villages bound to it (each settlement's
`lord` is his character id; his `holdings` list what he holds). Lords and their families are
characters (`Hero`) like any other.

## Families

At the start a lord has parents (living or not), 0-3 brothers and sisters, and with a 70%
chance a wife and 0-5 children. Lives move on: once a year (84 days) every member of a lord's
family ages a year and may die (1% a year when young, rising to 35% at 80); a married woman
of 16-45 has a 30% chance of a child. A lord who dies is succeeded by his eldest son, else
eldest daughter, else a brother or sister, else his widow, else a kinsman: the heir takes
his lands and his army. Marriages, and much else, are for later.

## Money and men

Income, kept simple: 0.002 silver per person living in his settlements, each day, times
each settlement's prosperity over its reference (docs/population.md).
With it a lord hires up to 3 men a day (20 silver each) while his army is below the number
of men he can lead (docs/units.md, Army size), he has the silver, and his wages stay under 80% of his income. Wages are
paid daily like everyone's. An army beaten to the last man is raised again at home.

## On the map

A lord's army (a banner in his people's colour):
- **War**: once his army is at 80% of what he can lead, he marches on the nearest settlement
  within 30 hexes that is not his and whose defenders (garrison and levy) are weaker (his strength > theirs ×
  1.3). He fights them; if they are beaten (or there are none), he does one of the four
  hostile things to it, by weight: conquer 4, ransack 3, enslave 2, exterminate 1.
- **Hunting**: otherwise he goes after weaker bandits within 12 hexes of any of his
  settlements (a chase is given up after 48 hours).
- Otherwise he goes home, where he sells his captives.

## The four hostile actions

After beating a settlement's defenders (the player on the spoils screen, a lord by weight):
- **Ransack**: take 0.05 silver a head × prosperity/50; prosperity drops by 25.
- **Exterminate**: put 30% of its people to the sword.
- **Enslave**: carry off as many as there is captive room for.
- **Conquer**: it becomes yours (its income too).

## Bandits

About 4 bands per 100 settlements, kept up by new bands appearing. A band (a dark spearhead)
has 6-18 men and a lair in the wilds at least 5 hexes from any settlement, roams within 10
hexes of it, and falls on weaker caravans within 6 hexes. Bandits draw no wages.

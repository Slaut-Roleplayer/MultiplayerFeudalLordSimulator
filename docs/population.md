# Population

`src/sim/world/population.gd`, rules in `data/campaign/population.json`. Runs every midnight
for every settlement.

## Growth

Each settlement has a **reference population**: its starting one. Only the player's doings
may change it for good (nothing does yet).

Daily change = population × 0.3% × (1 − r), where r is the mean of three ratios: the
settlement's, its culture's and the world's population over their references. So growth
slows when a place, its people or the world are crowded, and speeds up when they are thin.
By itself a settlement stays between 75% and 150% of its reference; only violence takes it
lower. A market's production, needs, workshops and income follow its population.

## Village militia

A village's militia is most of its able-bodied men: a sixth of its people. Militiamen
killed or carried off are people lost to the village. The militia refills from the people
by a tenth of the gap a day.

## Violence

At a village, "Attack the village" fights its militia. Once it is beaten, the spoils screen
offers to carry off villagers as prisoners (as many as you have room for) and to put the
village to the sword (30% of its people killed, once per victory).

## Abandoned villages

A village under a quarter of its reference population is abandoned at midnight:
- a ruin stays on the map ("Ruins of …"; no market, no militia);
- its people and what is left of its militia leave as refugees for the nearest village of
  their people, and join it on arrival;
- settlers leave the most crowded town (people over reference) — of the same people if the
  village was lost to anyone else, of another people if the player destroyed it — carrying
  half the lost village's reference population (at most a fifth of the town), and found a
  new village on arrival. It belongs to their people and their town's clan, has the lost
  village's reference population and a militia of the settlers' men. So the number of
  settlements stays the same.
- The new site is, for now, a random land hex off the rivers, at least 4 hexes from any
  settlement, that the settlers can walk to. The new village is named after a founder
  ("Ama's steading") and copies the way of life of another village of its people.

Nothing but the player attacks villages yet, so AI destruction has no cause in the game
for now; the path exists for when it does.

# Population

`src/sim/world/population.gd`, rules in `data/campaign/population.json`. Runs every midnight
for every settlement.

## Growth

The **references** are the starting population of each people and of the whole world (not
of single settlements). Only the player's doings may change them for good (nothing does yet).

Every settlement of a people changes daily by population × 0.3% × (1 − r), r being the mean
of its people's and the world's population over their references. Growth slows as a people
and the world fill up past their references and speeds up as they thin out, so they stay
well within 75%-150% of their references unless war takes them lower. A market's
production, needs, workshops and income follow its population.

## Village militia

A village's militia is most of its able-bodied men: a sixth of its people. Militiamen
killed or carried off are people lost to the village. The militia refills from the people
by a tenth of the gap a day.

## Violence

At any settlement, "Attack …" fights its garrison or militia. Once it is beaten, the spoils
screen offers to carry off people as prisoners (as many as you have room for) and to put the
place to the sword (30% of its people killed, once per victory). Villages, castles and
towns alike.

## Abandoned settlements

A settlement left with fewer than 50 people is abandoned at midnight:
- a ruin stays on the map ("Ruins of …"; no market, no defenders);
- its people and what is left of its defenders leave as refugees for the nearest village of
  their people, and join it on arrival;
- settlers leave the biggest town of the same people if the place was lost to anyone else,
  of another people if the player destroyed it (200-600 of them, at most 5% of the town),
  and found a new village on arrival, of their people and their town's clan, its militia
  their men. So the number of settlements stays the same. The new village is named after a
  founder ("Ama's steading") and copies the way of life of another village of its people.

## Where settlers go

They look at 300 random hexes within 40 hexes of their town and keep the best:
- **free land**: no settlement within 5 hexes; more room around is better, up to 12 hexes;
- **good ground**: lower travel cost is better; nothing above 6 (mountains), not water, not
  the river itself;
- **fresh water**: a river, lake or the shore next to it;
- **a road** within 3 hexes;
- **not too far from home**;
- **a random part**, so no pattern shows;
- and it must be **reachable** on foot from their town.
The weights are in `site` in population.json.

Nothing but the player attacks settlements yet, so loss to others has no cause in the game
for now; the path exists for when it does.

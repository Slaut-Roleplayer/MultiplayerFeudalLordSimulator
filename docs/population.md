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

## Levies and garrisons

In war a settlement calls its **levy**: a tenth of its people, given a crude club or spear and
a gambeson, in low spirits. They fight with the garrison; afterwards the survivors go home
(at once after a lord's assault, at midnight after the player's), and the fallen and the
captured are people lost. Towns and castles also keep a **garrison** of soldiers (see
docs/units.md), which refills a little each day.

## Prosperity

Every settlement has a prosperity from 0 to 100, starting at the reference, 50, and growing
by 0.05 a day. The lord's taxes follow it (people × 0.002 × prosperity / 50 a day).
Ransacking takes 0.05 silver per person × prosperity / 50 and drops prosperity by 25.

## Disasters

Tornadoes, droughts, floods, epidemics and fires: each kills a share of the people and takes
prosperity. The daily chance is 2% a year × (1 + 6 × how far prosperity stands above the
reference, as a share + 10 × how far the settlement's people stand above their reference, as
a share). A settlement at full prosperity whose people are 30% over their reference is struck
about ten times as often as an ordinary one.

## Violence

At any settlement without defences, "Attack …" fights its levy and garrison; behind defences
it is a siege (docs/sieges.md), and the levy stays called up for as long as it lasts. Once it is beaten, the spoils
screen offers the four hostile actions: ransack, exterminate, enslave, conquer
(docs/lords.md). Villages, castles and towns alike.

## Abandoned settlements

A settlement left with fewer than 50 people is abandoned at midnight:
- a ruin stays on the map ("Ruins of …"; no market, no defenders);
- its people and what is left of its defenders leave as refugees for the nearest village of
  their people, and join it on arrival;
- settlers leave the biggest town of the same people if the place was lost to anyone else,
  of another people if the player destroyed it (200-600 of them, at most 5% of the town),
  and found a new village on arrival, of their people and their town's clan. So the number of settlements stays the same. The new village is named after a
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

Lords at war attack settlements too (docs/lords.md).

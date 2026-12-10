# Sieges

Data: `data/campaign/sieges.json`. Code: `src/sim/world/sieges.gd` (the campaign side),
`src/battle_rt/siege_field.gd` (the defences on the battle field), `siege_scene.gd` (drawn in
3D), `commanders/siege_defence.gd` (the defenders), `src/ui/siege_panel.gd`.

## On the campaign map

A settlement with defences (anything but "none") is besieged, not simply attacked:
"Besiege …" at the settlement. The besieger camps there; marching more than a hex away lifts
the siege.

- **The defenders**: the garrison, and the levy called behind the walls for as long as the
  siege lasts (a besieged place keeps its levy overnight).
- **Their stores**: days of food by role (village 20, town 45, castle 60) times the kind's
  `stores` (a station with a well 2×, a wagon ring half). When they run out the defenders go
  hungry: their spirits fall 4 a day and 3% of them slip away each day; after 10 days hungry
  they yield. The settlement lies open to the besieger (the spoils screen: ransack,
  exterminate, enslave, conquer).
- **Siege works**, built while the days pass by half the besiegers' men, faster with
  Siegecraft (+10% a level, the party's best): ladders (6 man-hours each), as many as one for
  every 8 men (at most 24), then a ram (240 man-hours), then more ladders. A work appears only
  where the defences call for it: ladders where there is a wall to climb, a ram where a gate
  can be broken.
- **The assault**, when the besieger chooses ("Assault" on the siege screen): the battle
  (real-time or from the rear). Fought from the rear (the battle screen), the defences give
  the defenders a lasting edge: the kind's `hold`, divided by 1.6 with the works. Won: the
  place is the besieger's (the spoils screen). Thrown back: the works are spent.

**Lords** at war march on a settlement as before; behind defences they lay siege: they
assault once they have the works and strength over the defenders' × hold × 1.6, else wait for
hunger. Assaults between lords are reckoned, not fought on the field (the defenders' strength
× hold). **Relief**: a lord whose holding is besieged, within 40 hexes and stronger than the
besieger, marches to break the siege; if the besieger is you, he meets you and you fight or
give way (the siege is lifted).

## The 24 kinds of defences

Every kind on the map has its own entry in `sieges.json` `kinds`: its shape (an uneven ring;
a square compound; a wall across a pass), its size (by its people, or fixed for compounds and
forts), its rings of defences from the outside in (each a piece with its gates, and a ditch
before it if it has one), a rise, a water ring, open water behind (harbours), towers, how
thickly built it is inside, its stores, its hold, and fear (skulls on poles: the attackers'
spirits fall at the sight).

Pieces (`sieges.json` `pieces`): palisade, stockade, stone wall, brick wall, mud-brick wall,
compound wall, thorn hedge, wagons. Each has a height (what stops arrows and sight), a
thickness, a walk along its top (where the defenders stand, higher, behind a parapet that
stops a share of arrows: `cover`), whether ladders serve, whether men can clamber over it
(wagons, slowly), and how long it takes to cut a way through (a hedge: 25 man-seconds a
metre; a palisade 90; a mud-brick wall 400; stone: never). Gates have hit points by the piece
(a palisade's 600, a stone wall's 3000): a ram does 30 a second while 8 men are at it, men
with axes 1 a second each.

## On the battle field

The settlement stands on the defender's side of the field, as big as its houses need: one
house for every 12 people, each on its plot, at the kind's density (a few big towns are capped
at 900 m across to fit the field). Where a battle at a settlement would have a river, a siege
has none: the settlement's own water is its moat, its lake or its sea. The ground is levelled
inside (raised by its rise and falling away outside), ditches are dug before the rings that
have them, the water ring is lowered and filled, and nothing grows on or inside the defences.

**Streets and houses** (`sieges.json` `buildings`): a main street from every gate to the square
in the middle (straight two times in five, else winding); a street along the inside of the
wall; streets round the settlement following its walls (one every 55 m of radius); straight
streets across bigger places (one every 110 m); one more square every 160 m, and halls on the
squares of places 120 m across or more. Houses stand in up to three rows on both sides of every
street, each on a plot only a little bigger than itself: by a margin of 0.4-2 m chosen for the
place, then half to one and a half of that for each house; each house is set anywhere within
its plot's spare room, so no rows run perfectly straight. Huts are small (the Torc's round
houses 4-6 m across, with walls 2.2 m high), in the people's style. Gateways and stair feet are
kept clear. Streets and squares are drawn as bare earth.

**Walls**: a stone, brick or mud-brick wall is drawn as its body up to the walk, a parapet on
its outer edge, and merlons on it in one even rhythm all the way round.

**Up and down**: the walk on top of a ring is a level of its own. Men get up and down only by
the stairs (stone ramps, by every gate and every 35-45 m) or, on palisades and stockades,
ladders inside (by every gate and every 25 m; one man at a time). Attackers who come up a
ladder from outside fight along the walk and come down by the defenders' stairs; defenders
reach the walk the same way. Gateways and gaps cut through a ring are open at ground level.

The battle keeps the defences on a grid of 1 m cells: walls, buildings, closed gates and water
stop men; walls and buildings stop arrows below their tops and cut lines of sight. A man on a
wall's walk, a tower or a wagon stands higher: he sees and shoots further, arrows find him
behind the parapet less often, and men below can't strike him (nor he them) until they are up
there too.

**Getting in** (`SiegeField.route`): a man whose way leads through a ring goes by the nearest
open way: a gate broken, a gap cut, a ladder raised. With none open, the attackers work at the
defences: near a gate, with a ram, they man it; else they raise ladders (where ladders serve,
while there are ladders left: a man reaching the foot of the wall raises one there, unless one
stands within 8 m, and an attacker raises his own rather than go more than 12 m round to
another's); else they cut a gap (hedges, palisades, mud brick) or hack at the gate. A ladder
takes a man 4 seconds to climb, one at a time. Behind water, the only way is the causeway to
the gate. Wagons are clambered over anywhere, slowly. What is broken, cut or raised stays so
for the rest of the battle, its clashes too.

**The defenders** (`SiegeDefence`): archers along the outer ring's walk (or just behind a ring
that has none), on the stretch facing the attackers; infantry behind the gate nearest the
attackers; riders in the middle. Once the enemy is in (inside a ring, up on its walk, or in an
open gateway), the infantry and the riders go at him.

In an assault, a man who fights hand to hand goes for the nearest enemy at his own height
within 30 m before one up on a wall (or down below it) he can't reach.

`tests/rt_siege.gd` fights an assault on each kind; `tests/siege_views.gd` pictures them;
`tests/rt_shot.gd --siege=KIND` shows one in the battle view; `--besiege=ID [--days=N]` on the
command line lays siege to a settlement on the map.

## Choices made

- Compounds and caravanserais are drawn as open courts (no rooms along their walls).
- "Stilts over the water": the village stands on an island in a water ring, reached by a
  causeway; its houses are drawn on the ground, not on stilts.
- Sallies: the defenders never leave their walls.
- The assault is always the player's; a lord's siege of one of the player's own holdings is
  reckoned like any other between lords.

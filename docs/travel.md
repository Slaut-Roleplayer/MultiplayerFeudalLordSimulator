# Travel: terrain, roads, rivers and ships

Code: `src/campaign/world_data.gd` (costs and routing), `src/sim/nav/road_network.gd` (roads), `src/sim/world_sim.gd` (traffic and road building), `src/campaign/road_layer.gd` (drawing). Data: `data/campaign/nav.json` (from the importer) and `data/campaign/roads.json` (grown by `tools/roads/build_roads.gd`).

## The grid underneath

The map is cut into cells of one map unit (10 px; about 8 km north-south, 13 km east-west after the squash). Each cell stores, from the source world:

- a **terrain cost**: the biome's movement cost x the relief's (flat 1, hills 1.5, mountains 2.5, high mountains 5). Open grassland is 1.0; a forested hill 2.25; snowy high mountains 25;
- the **river** drawn through it, if any (2 river, 3 navigable river, 4 great river). Rivers are rasterised from the same lines that are painted on the map;
- its **water** kind (sea, lake, salt lake), matched to the painted coast.

Settlements are not on the hex centres: each one sits at a random spot inside its hex, the same at every import.

## Moving

A route is a list of points, and each segment is travelled one of three ways:

| how | travel-time factor |
|---|---|
| across country | the cell's terrain, plus 2 / 4 / 8 if a river (river / navigable / great) runs through it: fording is slow |
| on a road | 0.45, plus 0.08 per point of terrain cost above 1 (capped at 1.0); rivers are bridged |
| by boat | 1.0 on sea and lakes, 1.2 on salt lakes, 1.5 on navigable rivers |

Speed = base speed / factor. Wagons and the player go 20 map units a day on open grassland; ships 28 on open water. A group is only "on the road" while it follows the road's own line, not just because it stands in a road cell.

**Land routes** come out of `WorldData.find_route()`. It looks for road nodes within 8 cells of both ends. If the road between them carries most of the journey (between 60% and 160% of the straight distance), it walks to the road, follows it, and walks off. Otherwise it also works out the cross-country path and takes whichever is quicker.

**Rivers can be forded** for now, slowly. Every hour a group spends fording is counted per river cell; that's where bridges are wanted (the traffic overlay shows them in blue).

## Roads grow from traffic

Nobody decides where roads go: travel does.

- **Caravans**: each journey counts 1, plus up to 1 more for a full load.
- **Villagers**: each village and its town or castle count 0.3 a day. People walk to market.
- **Local dealers**: each delivery counts 0.05.

Counts are kept per pair of settlements. Every **30 days** (a "road season"), the busiest pairs not already linked by a road without a long detour (more than 1.5x the straight distance) get one. That's up to 25 roads and 3,500 px of new road a season, for pairs above a minimum traffic. Then all counts halve, so old habits fade.

Roads are planned on their own grid, where:
- each cell costs its terrain;
- crossing a river adds a bridge cost (1, 2.5 or 6 by river size), so roads share the few good crossings;
- cells that already have a road cost 0.3x, so new roads join old ones and networks grow.

Each road cell becomes a node placed off-centre in its cell, so roads don't follow the grid. Where a road crosses a river, a bridge is built (drawn as two short rails).

`tools/roads/build_roads.gd` grows the starting network: it runs the world 210 days from no roads and saves `roads.json`. The game loads it and keeps building roads every season while you play. Starting network: about 150 roads, 8,900 km, 80 bridges.

```
godot --headless --script res://tools/roads/build_roads.gd -- --days=210
```

## Ships

Every settlement within two cells of navigable water (sea, lake, or a river of class 3+) has a **harbour**, a docking point on the water. Port towns, and harbour towns of 15,000 people or more, keep a merchant ship: a caravan with `naval = true`, 500 capacity instead of 300, a crew, and the same trading AI. Its candidates and routes are only harbours (`MarketIndex.near_harbour`), and its paths run on the water grid, so a ship can sail up a great river to an inland city. Lakes and seas that don't connect are learned the first time a ship tries.

## Trading with travel time

Caravans estimate a trip without pathfinding:
- straight distance, times the terrain sampled along the line (eased, because real paths go around the worst ground);
- capped at 0.75 if both ends are near a road;
- with a factor measured over long runs.

The test reports actual against estimated trip time: about x0.95 for wagons and x1.0 for ships.

With terrain, roads and ships in place, over 120 days (`tests/test_economy.gd`):

| | count | median trading profit | trips |
|---|---|---|---|
| wagons | 92 | about 4,700 | 3,200 |
| ships | 38 | about 3,300 | 470 |

## On the map

- Roads are brown lines and bridges are small rails.
- Ships have a hull and a sail in their people's colour.
- **T** shows traffic: amber where groups travel (scaled to the busy cells), blue circles where they ford rivers. Sea lanes show up too.

## Known limits

- Ship paths follow the grid's 8 directions on open sea, so sea lanes look straight-edged. Smoothing them is a later job.
- Rivers are fordable everywhere, as asked; forbidding fords except at bridges is one line (make river cells solid for land groups) once the network is in place.
- A simulated day costs about 250 ms on the test machine (route-finding is most of it). On Fastest that may be heavy on a slow PC.

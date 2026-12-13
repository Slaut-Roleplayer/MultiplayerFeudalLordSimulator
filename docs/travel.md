# The map and travel: hexes, terrain, roads, rivers and ships

Code: `src/campaign/world_data.gd` (costs and routing), `src/sim/nav/road_network.gd` (roads), `src/sim/world_sim.gd` (traffic and road building), `src/campaign/road_layer.gd` (drawing). Data: `data/campaign/nav.json` (from the importer) and `data/campaign/roads.json` (grown by `tools/roads/build_roads.gd`).

## The hex grid

Travel happens on the source world's own hex grid: 500 x 290 pointy-top hexes, "odd-r" rows, 8 km a hex, squashed horizontally on the map (`HexGrid`). Each hex stores, from the source world (`data/campaign/nav.json`):

- a **terrain cost**: the biome's movement cost x the relief's (flat 1, hills 1.5, mountains 2.5, high mountains 5). Open grassland is 1.0; a forested hill 2.25; snowy high mountains 25;
- its **river** class (2 river, 3 navigable river, 4 great river), straight from the source world;
- its **water** kind (sea, lake, salt lake) and its **biome**.

Every hex has a **centre point with a fixed random offset**: the same every time, never the geometric centre. A settlement's hex uses the settlement's own position as its centre point. Groups move from centre point to centre point, and roads are chains of them, so neither looks like a grid. Press **G** on the map to see the hexes and their centre points. The mouse wheel zooms in steps of 15%, gliding there in about a fifth of a second, about the point under the mouse.

## How the map is painted

No picture of the map is stored. The game paints it live, for every pixel on screen, from the hex data (`src/campaign/hex_map.gdshader`), so it is sharp at any zoom (up to 8x) and shows exactly the hexes the game moves on:

- Each hex is a **patch of its biome's colour**, larger than the hex (1.3x), with a **noisy outline** (broad lobes plus a little brush texture, different for every hex), so neighbours overlap.
- Before painting, the grid is **bent by smooth noise** (about half a hex), so patches come out as irregular blobs rather than hexagons.
- **Land patches lie over water patches**, in a random order fixed per hex; water patches are noisy too, so coasts wander both ways. Near the centre of its true hex, a hex always shows its own land or water, so settlements stand on land and river mouths are in water.
- Two kinds of land **blend softly** into each other. Where land meets water the edge is crisp, with an **ink line**.
- **Relief** shades the land (light from the north-west, highlands paler) from a smoothed elevation raster; broad, smooth variations of tone break up large areas. The **sea** darkens with depth and shows depth contours. A faint paper texture covers everything.

**Rivers** are thin lines drawn over the map (`src/campaign/river_layer.gd`): 0.5 to 1.3 map pixels wide by size (a hex is about 6), never under one screen pixel, through the centre points of their hexes, smoothed. At 8 km a hex, the source world often runs a river along a shore for several hexes; here a river ends at the first hex where it touches its sea or lake, and travel counts river hexes the same way. Each ends at the very centre of that water hex, which is always inside the water, and takes the water's exact colour, with the same paper texture. A tributary takes the colour of the river it joins. So a river and its lake are one colour and the join can't be seen.

## Moving

A route is a list of points, and each segment is travelled one of three ways:

| how | travel-time factor |
|---|---|
| across country | the hex's terrain, plus 2 / 4 / 8 if it has a river (river / navigable / great): fording is slow |
| on a road | 0.45, plus 0.08 per point of terrain cost above 1 (capped at 1.0); rivers are bridged |
| by boat | 1.0 on sea and lakes, 1.2 on salt lakes, 1.5 on navigable rivers |

Speed = base speed / factor. Wagons and the player go 20 map units a day on open grassland; ships 28 on open water. A group is only "on the road" while it follows the road's own line, not just because it stands in a road hex.

Time on the map: Normal is about 96 seconds a day, Fast about 53, Fastest about 34.

**Land routes** come out of `WorldData.find_route()`, on a graph of the land hexes (each joined to its six neighbours). It looks for road hexes within 6 hexes of both ends. If the road between them carries most of the journey (between 60% and 160% of the straight distance), it walks to the road, follows it, and walks off. Otherwise it also works out the cross-country path and takes whichever is quicker. A path doesn't pass through the centre points of the hexes it starts and ends in: it goes from where the party stands straight on to the next hex, so a party never first walks back to its own hex's centre point, and from the hex before last straight to where it is going.

**Rivers can be forded** for now, slowly. Every hour a group spends fording is counted per river hex; that's where bridges are wanted (the traffic overlay shows them in blue).

## Roads grow from traffic

Nobody decides where roads go: travel does.

- **Caravans**: each journey counts 1, plus up to 1 more for a full load.
- **Villagers**: each village and its town or castle count 0.3 a day. People walk to market.
- **Local dealers**: each delivery counts 0.05.

Counts are kept per pair of settlements. Every **30 days** (a "road season"), the busiest pairs not already linked by a road without a long detour (more than 1.5x the straight distance) get one. That's up to 25 roads and 3,500 px of new road a season, for pairs above a minimum traffic. Then all counts halve, so old habits fade.

Roads are planned hex by hex from settlement to settlement, where:
- each hex costs its terrain;
- crossing a river adds a bridge cost (1, 2.5 or 6 by river size), so roads share the few good crossings;
- hexes that already have a road cost 0.3x, so new roads join old ones and networks grow.

A road is a chain of neighbouring hexes through their offset centre points. Where it crosses a river hex, a bridge is built (drawn as two short rails).

`tools/roads/build_roads.gd` grows the starting network: it runs the world 210 days from no roads and saves `roads.json`. The game loads it and keeps building roads every season while you play. Starting network: about 150 roads through 1,340 hexes, 7,500 km, 71 bridges.

```
godot --headless --script res://tools/roads/build_roads.gd -- --days=210
```

## Ships

Every settlement within two hexes of navigable water (sea, lake, or a river of class 3+) has a **harbour**, the centre point of that water hex. Port towns, and harbour towns of 15,000 people or more, keep a merchant ship: a caravan with `naval = true`, 500 capacity instead of 300, a crew, and the same trading AI. Its candidates and routes are only harbours (`MarketIndex.near_harbour`), and its paths run on the graph of water hexes, so a ship can sail up a great river to an inland city. Lakes and seas that don't connect are learned the first time a ship tries.

## Trading with travel time

Caravans estimate a trip without pathfinding:
- straight distance, times the terrain sampled along the line (eased, because real paths go around the worst ground);
- capped at 0.75 if both ends are near a road;
- with a factor measured over long runs.

The test reports actual against estimated trip time, to keep the estimate honest.

Over 120 days on hexes (`tests/test_economy.gd`):

| | count | median trading profit | trips |
|---|---|---|---|
| wagons | 92 | about 3,400 | 3,200 |
| ships | 33 | about 700 | 290 |

Ships run long voyages for thin margins for now; they need their own tuning.

## On the map

- Roads are brown lines and bridges are small rails.
- Ships have a hull and a sail in their people's colour.
- **T** shows traffic, hex by hex: amber where groups travel on land (scaled to the busy hexes), blue circles where they ford rivers. Ships don't count: there are no roads on the sea.
- **G** shows the hex grid and each hex's centre point (zoom in).

## Known limits

- Rivers are fordable everywhere, as asked; forbidding fords except at bridges means removing river hexes from the land graph once the network is in place.
- A simulated day costs about 0.5 s of computing on the test machine, mostly route-finding on the hex graphs. At about 34 s per game day on Fastest, that is under 2% of the time.
- Loading takes about 2 s (building the hex graphs).

## Map drawing notes

- Roads are drawn as smoothed curves from junction to junction (`RoadNetwork.polylines`), and
  travellers on a road follow the same smoothed line, so what you see is the path taken.
- A river that flows out of a lake starts inside that lake. A river that would leave a lake only to
  come back into it, or whose spring sits on the shore of the water it ends in, starts where it
  actually leaves the shore instead. Springs are drawn thinner.
- Rivers have the same ink banks as coastlines (`river_ink.gdshader`), erased over water so the
  ink runs on into the coastline at the mouth.

## Forests and mountains

Drawn by `SymbolLayer` from Kenney's Cartography Pack (CC0, `assets/map_symbols/`, rebuilt with
`tools/map_symbols/make_symbols.py <unzipped pack>`). The pack's outline symbols get their insides
filled so the ones in front hide the ones behind; the game tints the fill with the land's colour.
Each forest biome scatters its own mix of trees, thinned by noise into woods and clearings;
grassland, savanna and scrub get the odd lone tree or bush; hexes of terrain cost 5+ get peaks,
bigger where rougher. Everything is laid out top to bottom, so trees stack into a forest.
They are only drawn: movement still uses the terrain costs.

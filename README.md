# Multiplayer Feudal Lord Simulator

A co-op medieval sandbox in the spirit of Mount & Blade: up to four players share one realm, each a lord with a warband. Any player can pause time. Players can join a battle on either side.

Built with **Godot 4.5** (GDScript, Compatibility renderer, 2D campaign map). Iron age setting.

## Status

| Part | State |
|---|---|
| Heraldry and the shield maker | Working |
| Campaign map: world, 563 settlements, travel, time | Working |
| Economy: production, workshops, prices, caravans | Working (see docs/economy.md) |
| Units, items, characters, groups | Data and model in place |
| Terrain, roads grown from traffic, bridges, ships | Working (see docs/travel.md) |
| Lords, armies, battles | Next |
| Co-op (host-authoritative, 4 players) | Planned |

## Running

Open the folder in Godot 4.5 and press F5: the campaign map opens. The shield maker is `tools/shield_maker/shield_maker.tscn` (open it and press F6).

On the map: left click to travel to a point or a settlement, right or middle drag to pan, wheel to zoom, WASD to pan, Space to pause, 1/2/3 for speed (a game day lasts about 96, 53 or 34 seconds), F to find your party, T to show traffic, G to show the hex grid.

Run the tests headless:

```
godot --headless --script res://tests/test_heraldry.gd
godot --headless --script res://tests/test_campaign.gd
godot --headless --script res://tests/test_units.gd
godot --headless --script res://tests/test_economy.gd   # 120 simulated days, prints a report
```

## Layout

```
src/campaign/        the campaign map
  world_data.gd      loads data/campaign: factions, clans, settlements, navigation grid (AStarGrid2D)
  campaign_map.gd    scene root: camera, clock, input, HUD
  settlement_layer.gd  settlement markers and names
  party_token.gd     a party: shield token, route, movement by terrain
  group_layer.gd     caravans, ships (and later every group) on the map
  road_layer.gd      roads, bridges and the traffic overlay
  map_layer.gd       the map, painted live hex by hex by hex_map.gdshader
  river_layer.gd     rivers as lines that end in their lake or sea
src/sim/             the simulation, no drawing: runs headless
  world_sim.gd       markets, groups, clock, calibration, villagers and local dealers
  economy/           EconomyDB (data), Market (stock, prices, workshops), MarketIndex
  groups/            Group, Hero (named characters), UnitDB (units, items, names)
  ai/caravan_ai.gd   where a caravan goes and what it buys
  nav/hex_grid.gd    the hex grid: offset centre points, neighbours, point to hex
  nav/road_network.gd  roads as chains of hexes, bridges
data/campaign/       world.json, nav.json, rivers.json (tools/map_import), roads.json (tools/roads)
data/economy/        goods, recipes, products of the world, what each people consumes
data/units/          troops, equipment, names
docs/economy.md      how the economy works
docs/travel.md       the map, terrain, roads, rivers and ships
tools/roads/         grows the starting road network from simulated traffic
src/heraldry/        coats of arms: data, rules, drawing
  coat_of_arms.gd    CoatOfArms resource: code string, blazon, generator, cadet branches
  heraldry.gd        tinctures, divisions, ordinaries, shield geometry, paint_arms()
  charge_library.gd  built-in vector charges + drop-in SVG charges
  shield_view.gd     ShieldView control: draws a CoatOfArms at any size
assets/charges/      extra charges as white SVG silhouettes (CC0 / our own art only)
tools/shield_maker/  the shield maker tool
tools/map_import/    builds data/campaign from a ClaudeTooling world (Python)
tests/               headless tests
```

## Heraldry

A coat of arms has three layers:

1. **Field**: one tincture or divided in two (per pale, per fess, quarterly, chequy...).
2. **Ordinary**: a large band (chief, fess, bend, cross, chevron, bordure...).
3. **Charges**: one to three symbols (mullet, tower, key, fleur-de-lis...).

Tinctures are the two metals (or, argent) and five colours (gules, azure, vert, sable, purpure). The generator follows the **rule of tincture** (no metal on metal, no colour on colour), so random arms look right and read well at token size. The shield maker warns when hand-made arms break the rule.

### Arms codes

Arms are stored and sent over the network as a short code; each client draws the shield itself:

```
division.t1.t2.ordinary.tincture.charge.count.tincture
per_pale.gu.or.chief.az.tower.3.ar   =  Per pale gules and or, three towers argent, a chief azure
```

`CoatOfArms.random(rng)` is deterministic, so an AI lord's arms can also be stored as a single seed. `differenced(rng)` makes a cadet branch: the same arms with one small change.

### Adding charges

Drop a white silhouette SVG into `assets/charges/`. Its file name becomes its id (`axe.svg` → `axe`), and the game tints it. Use CC0 or original art only, and note the source in the SVG. Built-in charges are vector code in `charge_library.gd` and stay sharp at any size.

## The world

The campaign world comes from a simulated continent (hex grid, 8 km per hex: tectonics, climate, rivers, biomes, 1,500 years of history). `tools/map_import/import_world.py` turns it into game data:

- squashes the map horizontally (0.6) so the continent is less stretched;
- exports the hex grid: per hex terrain, biome, river and water, a smoothed relief raster, and rivers as chains of hexes. The game paints the map from this itself (see docs/travel.md);
- keeps about 560 of the 2,200 living settlements: **64 towns** (3 to 5 villages each), **86 castles** (1 to 3 villages each), **413 villages**. Each of the 10 peoples gets a share in proportion to the square root of its size, so small peoples still have a realm;
- the 10 peoples are the factions and their realms are the clans that hold the towns and castles;
- places each settlement at a random spot inside its hex, not on the hex centre;
- writes `nav.json`: per hex of the source grid, terrain cost (biome x relief), river class and kind of water. Roads are not taken from the source world; they grow from traffic (see docs/travel.md).

```
pip install numpy scipy
python tools/map_import/import_world.py D:/Roleplay/ClaudeTooling/worlds/map
```

A party covers about 20 map units a day on open grassland (roughly 160 to 260 km, since the squash makes x and y differ), about twice that on roads, much slower in forest, hills, marsh and when fording rivers.

## Credits

- Map symbols (trees, mountains): Cartography Pack by Kenney (www.kenney.nl), CC0.
- Weapon and shield icons: "Ancient Armory" by JoeRaig; horse: alizard (opengameart.org), CC0.

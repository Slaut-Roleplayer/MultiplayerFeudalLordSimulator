class_name WorldData
extends RefCounted
## The campaign world as loaded from data/campaign (made by tools/map_import).
##
## Positions are in map pixels. Travel happens on the source world's hex grid (HexGrid):
## each hex stores its terrain cost, its river and its water, and groups move from hex
## centre to hex centre. A map unit is cell_px pixels (one hex column before the squash).

const WORLD_PATH := "res://data/campaign/world.json"
const ROADS_PATH := "res://data/campaign/roads.json"
const NAV_PATH := "res://data/campaign/nav.json"
const RIVERS_PATH := "res://data/campaign/rivers.json"

var meta := {}
var factions := {} # id -> {id, name, colour: Color}
var clans := {} # id -> {id, name, kind, faction}
var settlements: Array[Dictionary] = []
var by_id := {} # int -> settlement
var cell_px := 10.0 # pixels per map unit (speeds are in map units per day)
var hex := HexGrid.new()
var costs := PackedByteArray() # per hex: terrain cost x10, 0 on water
var biome := PackedByteArray() # per hex: biome id of the source world
var relief := PackedFloat32Array() # elevation in metres on a raster of relief_res px per unit
var relief_size := Vector2i.ZERO
var relief_res := 2.0
var map_size := Vector2.ZERO # the whole map, in pixels
var land := AStar2D.new() # land hexes, weighted by off-road cost
var water_graph := AStar2D.new() # hexes boats can sail


static func load_default() -> WorldData:
	var w := WorldData.new()
	w.load_from(WORLD_PATH, NAV_PATH)
	return w


func load_from(world_path: String, nav_path: String) -> void:
	var data: Dictionary = _read_json(world_path)
	meta = data.get("meta", {})
	for f in data.get("factions", []):
		var c: Array = f["colour"]
		factions[f["id"]] = {"id": f["id"], "name": f["name"], "colour": Color8(int(c[0]), int(c[1]), int(c[2]))}
	for c in data.get("clans", []):
		clans[c["id"]] = c
	for s in data.get("settlements", []):
		var st: Dictionary = s.duplicate()
		st["id"] = int(s["id"])
		st["bound_to"] = int(s.get("bound_to", 0))
		st["pos"] = Vector2(float(s["x"]), float(s["y"]))
		st["population"] = int(s.get("population", 0))
		var v: Array[int] = []
		for i in s.get("villages", []):
			v.append(int(i))
		st["villages"] = v
		settlements.append(st)
		by_id[st["id"]] = st
	_load_nav(_read_json(nav_path))
	if FileAccess.file_exists(ROADS_PATH):
		roads.from_dict(_read_json(ROADS_PATH))


func faction_colour(id: String) -> Color:
	return factions.get(id, {}).get("colour", Color.GRAY)


func faction_name(id: String) -> String:
	return factions.get(id, {}).get("name", id)


func clan_name(id: String) -> String:
	return clans.get(id, {}).get("name", id)


func clan_kind(id: String) -> String:
	return clans.get(id, {}).get("kind", "")


## The largest town of a faction: a sensible place to start.
func capital_of(faction: String) -> Dictionary:
	var best := {}
	for s in settlements:
		if s["role"] == "town" and s["faction"] == faction:
			if best.is_empty() or s["population"] > best["population"]:
				best = s
	return best


# --- navigation ----------------------------------------------------------------
#
# Movement costs are travel-time factors: 1.0 is open grassland, 2.0 takes twice as long.
# Off-road, a hex costs its terrain (biome x relief, from the source world) plus a penalty if
# a river runs through it: fording is slow. On a road, a hex costs ROAD_BASE plus a little
# for rough terrain, and rivers are bridged. On water, boats pay WATER_COST.

const RIVER_PENALTY := {2: 2.0, 3: 4.0, 4: 8.0} # added to a river hex's cost, off-road
const ROAD_BASE := 0.45
const ROAD_TERRAIN := 0.08 # extra road cost per unit of terrain cost above 1
const WATER_COST := {1: 1.0, 2: 1.0, 3: 1.2} # sea, lake, salt lake
const RIVER_BOAT_COST := 1.5 # boats on navigable rivers
const ROAD_REACH := 6 # hexes: how far a traveller looks for a road to join

enum { MODE_LAND, MODE_ROAD, MODE_WATER }

var terrain := PackedFloat32Array() # off-road cost per hex, 0 = water
var river := PackedByteArray()
var water := PackedByteArray()
var roads := RoadNetwork.new()
var harbours := {} # settlement id -> dock point on navigable water
var settlement_hex := {} # settlement id -> hex id


func _load_nav(nav: Dictionary) -> void:
	cell_px = float(nav["px_per_unit"])
	hex.setup(int(nav["cols"]), int(nav["rows"]), cell_px, float(nav["squash"]), float(nav["row_height"]))
	costs = Marshalls.base64_to_raw(nav["cost"])
	river = Marshalls.base64_to_raw(nav["river"])
	water = Marshalls.base64_to_raw(nav["water"])
	biome = Marshalls.base64_to_raw(nav["biome"])
	map_size = Vector2(float(nav["units"][0]), float(nav["units"][1])) * cell_px
	var rel: Dictionary = nav["relief"]
	relief_res = float(rel["res_per_unit"])
	relief_size = Vector2i(int(rel["size"][0]), int(rel["size"][1]))
	var raw := Marshalls.base64_to_raw(rel["data"])
	relief.resize(relief_size.x * relief_size.y)
	for i in relief.size():
		relief[i] = float(raw.decode_u16(i * 2)) - 10000.0
	var n := hex.count()
	# A settlement's hex is centred on the settlement itself.
	for s in settlements:
		var h := int(s.get("hex", -1))
		if h < 0:
			h = hex.id_at(s["pos"])
		settlement_hex[s["id"]] = h
		hex.set_centre(h, s["pos"])
	terrain.resize(n)
	for i in n:
		terrain[i] = 0.0 if costs[i] == 0 else costs[i] / 10.0 + RIVER_PENALTY.get(int(river[i]), 0.0)
	for i in n:
		if terrain[i] > 0.0:
			land.add_point(i, hex.centre(i), terrain[i])
		var wc := boat_cost(i)
		if wc > 0.0:
			water_graph.add_point(i, hex.centre(i), wc)
	for i in n:
		var on_land := terrain[i] > 0.0
		var on_water := water_graph.has_point(i)
		if not on_land and not on_water:
			continue
		for j in hex.neighbours(i):
			if j < i:
				continue # each pair once
			if on_land and terrain[j] > 0.0:
				land.connect_points(i, j)
			if on_water and water_graph.has_point(j):
				water_graph.connect_points(i, j)
	roads.setup(hex)
	_find_harbours()


## Settlements within two hexes of navigable water have a harbour; boats dock there.
func _find_harbours() -> void:
	for s in settlements:
		var best := -1
		var best_d := INF
		for h in hex.within(settlement_hex[s["id"]], 2):
			if water_graph.has_point(h):
				var d := hex.centre(h).distance_squared_to(s["pos"])
				if d < best_d:
					best_d = d
					best = h
		if best >= 0:
			harbours[s["id"]] = hex.centre(best)


## Elevation in metres at a map point (bilinear, like the map shader).
func elevation_at(p: Vector2) -> float:
	var x := clampf(p.x / cell_px * relief_res - 0.5, 0.0, relief_size.x - 1.001)
	var y := clampf(p.y / cell_px * relief_res - 0.5, 0.0, relief_size.y - 1.001)
	var x0 := int(x)
	var y0 := int(y)
	var fx := x - x0
	var fy := y - y0
	var w := relief_size.x
	var a := lerpf(relief[y0 * w + x0], relief[y0 * w + x0 + 1], fx)
	var b := lerpf(relief[(y0 + 1) * w + x0], relief[(y0 + 1) * w + x0 + 1], fx)
	return lerpf(a, b, fy)


func hex_at(p: Vector2) -> int:
	var h := hex.id_at(p)
	return h if h >= 0 else 0


## Off-road travel-time factor at a point (water counts as 1, so nobody gets stuck on a shore).
func cost_at(p: Vector2) -> float:
	var t := terrain[hex_at(p)]
	return 1.0 if t == 0.0 else t


func is_land(p: Vector2) -> bool:
	return terrain[hex_at(p)] > 0.0


## Cost of a road hex: fast, a little slower in rough country, rivers bridged.
func road_cost(h: int) -> float:
	var t := costs[h] / 10.0 if costs[h] > 0 else 1.0
	return minf(1.0, ROAD_BASE + ROAD_TERRAIN * maxf(0.0, t - 1.0))


## Cost for boats; 0 where boats can't go.
func boat_cost(h: int) -> float:
	if water[h] > 0:
		return WATER_COST.get(int(water[h]), 1.0)
	if river[h] >= 3:
		return RIVER_BOAT_COST
	return 0.0


## Travel-time factor for moving in `mode` at point p.
func mode_cost(mode: int, p: Vector2) -> float:
	var h := hex_at(p)
	match mode:
		MODE_ROAD:
			return road_cost(h)
		MODE_WATER:
			var w := boat_cost(h)
			return w if w > 0.0 else 1.0
	return cost_at(p)


## A route from `from` to `to` through hex centres: {points, modes (one per segment), cost}.
## Land routes compare joining the nearest roads with going cross-country; boats sail
## between harbours. Empty points if there is no way.
func find_route(from: Vector2, to: Vector2, naval := false) -> Dictionary:
	if naval:
		return _leg(water_graph, from, to, MODE_WATER)
	# Try the roads first: if a road carries most of the journey, take it without also
	# working out the whole cross-country path (that search is the expensive one).
	var ra := roads.nearest(from, ROAD_REACH)
	var rb := roads.nearest(to, ROAD_REACH)
	var via_road := {}
	if ra >= 0 and rb >= 0 and ra != rb:
		var ids := roads.route(ra, rb)
		if ids.size() >= 2:
			var leg1 := _leg(land, from, roads.node_pos(ra), MODE_LAND)
			var leg3 := _leg(land, roads.node_pos(rb), to, MODE_LAND)
			var road_pts := PackedVector2Array()
			var road_cost_total := 0.0
			var road_len := 0.0
			for i in ids.size():
				road_pts.append(roads.node_pos(ids[i]))
				if i > 0:
					var seg := road_pts[i - 1].distance_to(road_pts[i])
					road_len += seg
					road_cost_total += seg * road_cost(ids[i])
			if not leg1["points"].is_empty() and not leg3["points"].is_empty():
				# follow the road's smoothed line, as it is drawn
				var curve := RoadNetwork.smooth(road_pts, 3)
				via_road = _join([leg1, {"points": curve, "modes": _modes(curve.size(), MODE_ROAD), "cost": road_cost_total}, leg3])
				var straight := from.distance_to(to)
				if road_len >= straight * 0.6 and road_len <= straight * 1.6:
					return via_road
	var best := _leg(land, from, to, MODE_LAND)
	if not via_road.is_empty() and float(via_road["cost"]) < float(best["cost"]):
		return via_road
	return best


## A path on one hex graph from a point to a point, through hex centres.
func _leg(graph: AStar2D, from: Vector2, to: Vector2, mode: int) -> Dictionary:
	var none := {"points": PackedVector2Array(), "modes": PackedByteArray(), "cost": INF}
	var a := _nearest_on(graph, from)
	var b := _nearest_on(graph, to)
	if a < 0 or b < 0:
		return none
	var pts := PackedVector2Array([from])
	var cost := 0.0
	if a != b:
		var ids := graph.get_id_path(a, b)
		if ids.is_empty():
			return none
		for i in ids.size():
			pts.append(hex.centre(ids[i]))
			if i > 0:
				cost += hex.centre(ids[i - 1]).distance_to(hex.centre(ids[i])) * graph.get_point_weight_scale(ids[i])
	pts.append(to)
	cost += from.distance_to(pts[1]) + pts[pts.size() - 2].distance_to(to)
	# not by the middles of the hexes he starts and ends in: from where he stands straight on
	# to the next hex (else he would first walk back to his own hex's middle), and from the
	# hex before the last straight to where he is going
	if pts.size() >= 4:
		pts.remove_at(pts.size() - 2)
		pts.remove_at(1)
	return {"points": pts, "modes": _modes(pts.size(), mode), "cost": cost}


static func _modes(n_points: int, mode: int) -> PackedByteArray:
	var m := PackedByteArray()
	m.resize(maxi(0, n_points - 1))
	m.fill(mode)
	return m


## Glues legs end to end; each leg's modes describe its own segments.
static func _join(legs: Array) -> Dictionary:
	var pts := PackedVector2Array()
	var modes := PackedByteArray()
	var cost := 0.0
	for leg in legs:
		var lp: PackedVector2Array = leg["points"]
		var lm: PackedByteArray = leg["modes"]
		if lp.is_empty():
			continue
		if not pts.is_empty():
			modes.append(MODE_LAND) # step from one leg onto the next
		pts.append_array(lp)
		modes.append_array(lm)
		cost += float(leg["cost"])
	return {"points": pts, "modes": modes, "cost": cost}


## Plain land path (kept for tests and simple uses).
func find_path(from: Vector2, to: Vector2) -> PackedVector2Array:
	return find_route(from, to)["points"]


## The hex of a graph nearest to a point: its own hex if on the graph, else the closest
## within a few rings.
func _nearest_on(graph: AStar2D, p: Vector2) -> int:
	var h := hex.id_at(p)
	if h < 0:
		return graph.get_closest_point(p)
	if graph.has_point(h):
		return h
	var best := -1
	var best_d := INF
	for c in hex.within(h, 4):
		if graph.has_point(c):
			var d := hex.centre(c).distance_squared_to(p)
			if d < best_d:
				best_d = d
				best = c
	return best if best >= 0 else graph.get_closest_point(p)


static func _read_json(path: String) -> Variant:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Could not read " + path)
		return {}
	return JSON.parse_string(text)

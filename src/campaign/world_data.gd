class_name WorldData
extends RefCounted
## The campaign world as loaded from data/campaign (made by tools/map_import).
##
## Positions are in map pixels. The navigation grid has one cell per map unit
## (cell_px pixels); each cell stores a movement cost x10, 0 meaning impassable.

const WORLD_PATH := "res://data/campaign/world.json"
const ROADS_PATH := "res://data/campaign/roads.json"
const NAV_PATH := "res://data/campaign/nav.json"
const MAP_TEXTURE := "res://data/campaign/map.png"

var meta := {}
var factions := {} # id -> {id, name, colour: Color}
var clans := {} # id -> {id, name, kind, faction}
var settlements: Array[Dictionary] = []
var by_id := {} # int -> settlement
var nav_size := Vector2i.ZERO
var cell_px := 10.0
var costs := PackedByteArray()
var astar := AStarGrid2D.new()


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
# Off-road, a cell costs its terrain (biome x relief, from the source world) plus a penalty if
# a river runs through it: fording is slow. On a road, a cell costs ROAD_BASE plus a little
# for rough terrain, and rivers are bridged. On water, boats pay WATER_COST.

const RIVER_PENALTY := {2: 2.0, 3: 4.0, 4: 8.0} # added to the cost of a river cell, off-road
const ROAD_BASE := 0.45
const ROAD_TERRAIN := 0.08 # extra road cost per unit of terrain cost above 1
const WATER_COST := {1: 1.0, 2: 1.0, 3: 1.2} # sea, lake, salt lake
const RIVER_BOAT_COST := 1.5 # boats on navigable rivers
const ROAD_REACH := 8 # cells: how far a traveller looks for a road to join

enum { MODE_LAND, MODE_ROAD, MODE_WATER }

var terrain := PackedFloat32Array() # off-road cost per cell, 0 = water
var river := PackedByteArray()
var water := PackedByteArray()
var water_astar := AStarGrid2D.new()
var roads := RoadNetwork.new()
var harbours := {} # settlement id -> dock point on navigable water


func _load_nav(nav: Dictionary) -> void:
	nav_size = Vector2i(int(nav["width"]), int(nav["height"]))
	cell_px = float(nav["cell_px"])
	costs = Marshalls.base64_to_raw(nav["cost"])
	river = Marshalls.base64_to_raw(nav.get("river", ""))
	water = Marshalls.base64_to_raw(nav.get("water", ""))
	var n := nav_size.x * nav_size.y
	if river.size() != n:
		river.resize(n)
		river.fill(0)
	if water.size() != n:
		water.resize(n)
		for i in n:
			water[i] = 1 if costs[i] == 0 else 0
	terrain.resize(n)
	for i in n:
		var c := costs[i]
		terrain[i] = 0.0 if c == 0 else c / 10.0 + RIVER_PENALTY.get(int(river[i]), 0.0)
	for grid in [astar, water_astar]:
		grid.region = Rect2i(Vector2i.ZERO, nav_size)
		grid.cell_size = Vector2(cell_px, cell_px)
		grid.offset = Vector2(cell_px, cell_px) * 0.5
		grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		grid.update()
	for y in nav_size.y:
		for x in nav_size.x:
			var i := y * nav_size.x + x
			var p := Vector2i(x, y)
			if terrain[i] == 0.0:
				astar.set_point_solid(p, true)
			else:
				astar.set_point_weight_scale(p, terrain[i])
			var wc := boat_cost_cell(i)
			if wc == 0.0:
				water_astar.set_point_solid(p, true)
			else:
				water_astar.set_point_weight_scale(p, wc)
	roads.setup(nav_size.x, cell_px)
	_find_harbours()


## Settlements within two cells of navigable water have a harbour; boats dock there.
func _find_harbours() -> void:
	for s in settlements:
		var c := cell_of(s["pos"])
		var best := Vector2i(-1, -1)
		var best_d := INF
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var p := c + Vector2i(dx, dy)
				if not water_astar.is_in_boundsv(p) or water_astar.is_point_solid(p):
					continue
				var d := (Vector2(p) + Vector2(0.5, 0.5)) * cell_px - (s["pos"] as Vector2)
				if d.length_squared() < best_d:
					best_d = d.length_squared()
					best = p
		if best.x >= 0:
			harbours[s["id"]] = (Vector2(best) + Vector2(0.5, 0.5)) * cell_px


func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(clampi(int(p.x / cell_px), 0, nav_size.x - 1), clampi(int(p.y / cell_px), 0, nav_size.y - 1))


func cell_index(p: Vector2) -> int:
	var c := cell_of(p)
	return c.y * nav_size.x + c.x


## Off-road travel-time factor at a point (water counts as 1, so nobody gets stuck on a shore).
func cost_at(p: Vector2) -> float:
	var t := terrain[cell_index(p)]
	return 1.0 if t == 0.0 else t


func is_land(p: Vector2) -> bool:
	return terrain[cell_index(p)] > 0.0


## Cost of a road cell: fast, a little slower in rough country, rivers bridged.
func road_cost_cell(i: int) -> float:
	var t := costs[i] / 10.0 if costs[i] > 0 else 1.0
	return minf(1.0, ROAD_BASE + ROAD_TERRAIN * maxf(0.0, t - 1.0))


## Cost for boats; 0 where boats can't go.
func boat_cost_cell(i: int) -> float:
	if water[i] > 0:
		return WATER_COST.get(int(water[i]), 1.0)
	if river[i] >= 3:
		return RIVER_BOAT_COST
	return 0.0


## Travel-time factor for a segment moved in `mode` at point p.
func mode_cost(mode: int, p: Vector2) -> float:
	var i := cell_index(p)
	match mode:
		MODE_ROAD:
			return road_cost_cell(i)
		MODE_WATER:
			var w := boat_cost_cell(i)
			return w if w > 0.0 else 1.0
	return cost_at(p)


## A route from `from` to `to`: {points, modes (one per segment), cost (time factor x px)}.
## Land routes compare going cross-country with joining the nearest roads; boats sail
## between harbours. Empty points if there is no way.
func find_route(from: Vector2, to: Vector2, naval := false) -> Dictionary:
	if naval:
		return _water_route(from, to)
	var a := _nearest_open(cell_of(from))
	var b := _nearest_open(cell_of(to))
	if a.x < 0 or b.x < 0:
		return {"points": PackedVector2Array(), "modes": PackedByteArray(), "cost": INF}
	# Try the roads first: if a road carries most of the journey, take it without also
	# working out the whole cross-country path (that search is the expensive one).
	var ra := roads.nearest(from, ROAD_REACH)
	var rb := roads.nearest(to, ROAD_REACH)
	var via_road := {}
	if ra >= 0 and rb >= 0 and ra != rb:
		var ids := roads.route(ra, rb)
		if ids.size() >= 2:
			var pa := roads.node_pos(ra)
			var pb := roads.node_pos(rb)
			var leg1 := _land_leg(from, pa, a, _nearest_open(cell_of(pa)))
			var leg3 := _land_leg(pb, to, _nearest_open(cell_of(pb)), b)
			var road_pts := PackedVector2Array()
			var road_cost := 0.0
			var road_len := 0.0
			for i in ids.size():
				road_pts.append(roads.node_pos(ids[i]))
				if i > 0:
					var seg := road_pts[i - 1].distance_to(road_pts[i])
					road_len += seg
					road_cost += seg * road_cost_cell(ids[i])
			if not leg1["points"].is_empty() and not leg3["points"].is_empty():
				via_road = _join([leg1, {"points": road_pts, "modes": _modes(road_pts.size(), MODE_ROAD), "cost": road_cost}, leg3])
				var straight := from.distance_to(to)
				if road_len >= straight * 0.6 and road_len <= straight * 1.6:
					return via_road
	var best := _land_leg(from, to, a, b)
	if not via_road.is_empty() and float(via_road["cost"]) < float(best["cost"]):
		return via_road
	return best


func _land_leg(from: Vector2, to: Vector2, a: Vector2i, b: Vector2i) -> Dictionary:
	if a == b:
		var pts := PackedVector2Array([from, to])
		return {"points": pts, "modes": _modes(2, MODE_LAND), "cost": from.distance_to(to) * cost_at(from)}
	var path := astar.get_point_path(a, b)
	if path.is_empty():
		return {"points": PackedVector2Array(), "modes": PackedByteArray(), "cost": INF}
	path[0] = from
	path[path.size() - 1] = to
	var cost := 0.0
	for i in range(1, path.size()):
		cost += path[i - 1].distance_to(path[i]) * cost_at((path[i - 1] + path[i]) * 0.5)
	path = _simplify(path)
	return {"points": path, "modes": _modes(path.size(), MODE_LAND), "cost": cost}


func _water_route(from: Vector2, to: Vector2) -> Dictionary:
	var none := {"points": PackedVector2Array(), "modes": PackedByteArray(), "cost": INF}
	var a := _nearest_water(cell_of(from))
	var b := _nearest_water(cell_of(to))
	if a.x < 0 or b.x < 0:
		return none
	var path := water_astar.get_point_path(a, b)
	if path.is_empty():
		return none
	var pts := PackedVector2Array([from])
	pts.append_array(_simplify(path))
	pts.append(to)
	var cost := 0.0
	for i in range(1, pts.size()):
		cost += pts[i - 1].distance_to(pts[i]) * mode_cost(MODE_WATER, (pts[i - 1] + pts[i]) * 0.5)
	return {"points": pts, "modes": _modes(pts.size(), MODE_WATER), "cost": cost}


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


func _nearest_open(c: Vector2i) -> Vector2i:
	return _nearest_in(astar, c)


func _nearest_water(c: Vector2i) -> Vector2i:
	return _nearest_in(water_astar, c)


static func _nearest_in(grid: AStarGrid2D, c: Vector2i) -> Vector2i:
	if grid.is_in_boundsv(c) and not grid.is_point_solid(c):
		return c
	for r in range(1, 25):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dy) != r:
					continue
				var p := c + Vector2i(dx, dy)
				if grid.is_in_boundsv(p) and not grid.is_point_solid(p):
					return p
	return Vector2i(-1, -1)


## Drops points that continue in the same direction.
static func _simplify(path: PackedVector2Array) -> PackedVector2Array:
	if path.size() < 3:
		return path
	var out := PackedVector2Array([path[0]])
	for i in range(1, path.size() - 1):
		var d1 := (path[i] - out[out.size() - 1]).normalized()
		var d2 := (path[i + 1] - path[i]).normalized()
		if d1.dot(d2) < 0.999:
			out.append(path[i])
	out.append(path[path.size() - 1])
	return out


static func _read_json(path: String) -> Variant:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Could not read " + path)
		return {}
	return JSON.parse_string(text)

class_name WorldData
extends RefCounted
## The campaign world as loaded from data/campaign (made by tools/map_import).
##
## Positions are in map pixels. The navigation grid has one cell per map unit
## (cell_px pixels); each cell stores a movement cost x10, 0 meaning impassable.

const WORLD_PATH := "res://data/campaign/world.json"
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

func _load_nav(nav: Dictionary) -> void:
	nav_size = Vector2i(int(nav["width"]), int(nav["height"]))
	cell_px = float(nav["cell_px"])
	costs = Marshalls.base64_to_raw(nav["cost"])
	astar.region = Rect2i(Vector2i.ZERO, nav_size)
	astar.cell_size = Vector2(cell_px, cell_px)
	astar.offset = Vector2(cell_px, cell_px) * 0.5
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()
	for y in nav_size.y:
		for x in nav_size.x:
			var c := costs[y * nav_size.x + x]
			if c == 0:
				astar.set_point_solid(Vector2i(x, y), true)
			else:
				astar.set_point_weight_scale(Vector2i(x, y), c / 10.0)


func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(clampi(int(p.x / cell_px), 0, nav_size.x - 1), clampi(int(p.y / cell_px), 0, nav_size.y - 1))


## Movement cost multiplier at a point (1.0 = open grassland). Water counts as 1 so a
## party standing on a shore never gets stuck.
func cost_at(p: Vector2) -> float:
	var c := cell_of(p)
	var v := costs[c.y * nav_size.x + c.x]
	return 1.0 if v == 0 else v / 10.0


func is_land(p: Vector2) -> bool:
	var c := cell_of(p)
	return costs[c.y * nav_size.x + c.x] != 0


## A path of map points from `from` to `to`, over land. Empty if there is none.
func find_path(from: Vector2, to: Vector2) -> PackedVector2Array:
	var a := _nearest_open(cell_of(from))
	var b := _nearest_open(cell_of(to))
	if a.x < 0 or b.x < 0:
		return PackedVector2Array()
	var path := astar.get_point_path(a, b, true)
	if path.is_empty():
		return path
	path[0] = from
	if b == cell_of(to):
		path[path.size() - 1] = to
	return _simplify(path)


func _nearest_open(c: Vector2i) -> Vector2i:
	if not astar.is_point_solid(c):
		return c
	for r in range(1, 25):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dy) != r:
					continue
				var p := c + Vector2i(dx, dy)
				if astar.is_in_boundsv(p) and not astar.is_point_solid(p):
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

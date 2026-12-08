class_name BuildingLayer
extends Node2D
## Every settlement drawn as its buildings: one for every PEOPLE_PER_BUILDING inhabitants,
## lined up along a street plan grown from a plaza (more plazas in big towns), the main
## streets heading off along the roads that leave the settlement. Buildings come from the
## sprite sheets in assets/buildings, chosen by the settlement's people
## (data/campaign/building_styles.json). Nothing is built on water, rivers or roads, or on
## ground closer to another settlement.
##
## The layout is computed off the main thread (by SymbolLayer, before the trees, which then
## keep clear of the houses) and drawn in chunks so the renderer skips what is off screen.

const ATLAS := "res://assets/buildings/buildings.png"
const ATLAS_JSON := "res://assets/buildings/buildings.json"
const STYLES_JSON := "res://data/campaign/building_styles.json"

const PEOPLE_PER_BUILDING := 7.0
# Sized so that with ~20 hexes on screen each house can be made out, and further out
# a settlement becomes a patchwork of tiny roofs.
const MAX_BUILDINGS := 1200 # no settlement draws more: the biggest city is about 5 hexes across
const SHEET_PX := 0.0064 # world px per sprite-sheet px: a common house is about 0.55 px wide
const PLOT := 0.58 # spacing of buildings along a street, world px
const STREET := 0.18 # half the width of a street
const DEPTH := 0.48 # how far back a building stands from its street
const ROW := 2.0 * (STREET + DEPTH) # from one street to the next: two rows of houses back to back
const CHUNK := 96.0 # world px per drawing chunk
const CELL := 0.2 # grid of cells kept clear for roads and rivers, world px
const RIVER_CLEAR := 0.8 # no building this close to a river's line, world px
const ROAD_CLEAR := 0.35 # nor to a road's

var world: WorldData
var painted: PaintedMap
var built_count := 0
var wanted_count := 0

var _rects := {} # sprite key -> Rect2 in UV
var _size := {} # sprite key -> size in world px
var _styles := {}
var _peoples := {}
var _road_cells := {}
var _owner := PackedInt32Array() # per hex: index of the settlement whose ground it is
var _coastal := PackedByteArray() # per hex: 1 if it or a neighbour is water
var _chunks := {} # Vector2i -> bucketed instances


func setup(p_world: WorldData, p_painted: PaintedMap, rivers: RiverLayer) -> void:
	world = p_world
	painted = p_painted
	for r in rivers.rivers:
		_river_lines.append(r["points"])
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ATLAS_JSON))
	var size := Vector2(meta["size"][0], meta["size"][1])
	for key in meta["sprites"]:
		var r: Array = meta["sprites"][key]
		_rects[key] = Rect2(Vector2(r[0], r[1]) / size, Vector2(r[2], r[3]) / size)
		_size[key] = Vector2(r[4], r[5]) * SHEET_PX
	var st: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(STYLES_JSON))
	_styles = st["styles"]
	_peoples = st["peoples"]


## Runs on the worker thread: plans every settlement.
func layout() -> void:
	var t0 := Time.get_ticks_msec()
	_claim_ground()
	_mark_roads()
	var rng := RandomNumberGenerator.new()
	for i in world.settlements.size():
		_plan(i, rng)
	print("buildings: %d of %d placed in %d ms" % [built_count, wanted_count, Time.get_ticks_msec() - t0])


## Runs on the main thread once layout() is done.
func make_meshes() -> void:
	var img: Image = (load(ATLAS) as Texture2D).get_image()
	img.decompress()
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://src/campaign/symbols.gdshader")
	var quad := SymbolLayer.quad()
	var keys := _chunks.keys()
	keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	for k in keys:
		var buckets: Dictionary = _chunks[k]
		var ys := buckets.keys()
		ys.sort()
		var n := 0
		for y in ys:
			n += buckets[y].size()
		var buf := PackedFloat32Array()
		buf.resize(n * 12)
		var o := 0
		for y in ys:
			for s in buckets[y]:
				var p: Vector2 = s[0]
				var sz: Vector2 = s[1]
				var r: Rect2 = s[2]
				buf[o] = sz.x
				buf[o + 3] = p.x
				buf[o + 5] = sz.y
				buf[o + 7] = p.y
				buf[o + 8] = r.position.x
				buf[o + 9] = r.position.y
				buf[o + 10] = r.size.x
				buf[o + 11] = r.size.y
				o += 12
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_2D
		mm.use_custom_data = true
		mm.mesh = quad
		mm.instance_count = n
		mm.buffer = buf
		var mi := MultiMeshInstance2D.new()
		mi.multimesh = mm
		mi.texture = tex
		mi.material = mat
		mi.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		add_child(mi)
	_chunks.clear()


## Inside a settlement's built-up ground (trees keep out).
func in_town(p: Vector2) -> bool:
	var h := world.hex.id_at(p)
	if h < 0 or _owner[h] < 0:
		return false
	var i := _owner[h]
	return p.distance_to(world.settlements[i]["pos"]) < _radius(i) * 1.45


## Roads and rivers through settlements: cells where nothing may be built.
func _mark_roads() -> void:
	if _road_lines.is_empty():
		_road_lines = world.roads.polylines()
	for line in _road_lines:
		_mark_line(line, ROAD_CLEAR)
	for line in _river_lines:
		_mark_line(line, RIVER_CLEAR)


func _mark_line(line: PackedVector2Array, clear: float) -> void:
	var rc := int(ceil(clear / CELL))
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		var h := world.hex.id_at(a)
		if h < 0 or _owner[h] < 0:
			continue
		var steps := int(ceil(a.distance_to(b) / CELL)) + 1
		for k in steps + 1:
			var c := Vector2i((a.lerp(b, float(k) / steps) / CELL).floor())
			for dy in range(-rc, rc + 1):
				for dx in range(-rc, rc + 1):
					if dx * dx + dy * dy <= rc * rc:
						_road_cells[c + Vector2i(dx, dy)] = true


func _count(i: int) -> int:
	return clampi(int(float(world.settlements[i].get("population", 700)) / PEOPLE_PER_BUILDING), 3, MAX_BUILDINGS)


## How far a settlement's buildings reach (they fill a disc at a set density).
func _radius(i: int) -> float:
	var per := PLOT * ROW * 0.5 / 0.8 # a plot, plus its share of cross streets, plazas, gardens
	return sqrt(_count(i) * per / PI) + PLOT * 3.0


## Each hex belongs to the settlement that reaches it first, big ones reaching further.
func _claim_ground() -> void:
	var hx := world.hex
	var hex_w := hx.squash * hx.unit
	_owner.resize(hx.count())
	_owner.fill(-1)
	_coastal.resize(hx.count())
	for h in hx.count():
		if world.water[h] > 0:
			_coastal[h] = 1
			for nb in hx.neighbours(h):
				_coastal[nb] = 1
	var best := PackedFloat32Array()
	best.resize(hx.count())
	best.fill(1e9)
	for i in world.settlements.size():
		var s: Dictionary = world.settlements[i]
		var c: Vector2 = s["pos"]
		var r := _radius(i)
		var h0: int = world.settlement_hex[s["id"]]
		for h in hx.within(h0, int(ceil(r * 1.4 / hex_w)) + 2):
			var d := hx.base_centre(h).distance_to(c) - r
			if d < best[h]:
				best[h] = d
				_owner[h] = i


func _pick(pool: Array, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for e in pool:
		total += float(e["weight"])
	var x := rng.randf() * total
	var chosen: Dictionary = pool[0]
	for e in pool:
		x -= float(e["weight"])
		if x <= 0.0:
			chosen = e
			break
	var list: Array = _styles[chosen["style"]][chosen["role"]]
	return list[rng.randi() % list.size()]


func _fort_sprite(key: String, rng: RandomNumberGenerator) -> String:
	var list: Array = _styles["forts"][key]
	return list[rng.randi() % list.size()]


func _free(p: Vector2, i: int, _size_px: Vector2) -> bool:
	var h := world.hex.id_at(p)
	if h < 0 or _owner[h] != i or world.terrain[h] <= 0.0:
		return false
	if _road_cells.has(Vector2i((p / CELL).floor())) or _road_cells.has(Vector2i(((p + Vector2(0, -DEPTH * 0.6)) / CELL).floor())):
		return false
	return painted.land_around(p, 0.15) if _coastal[h] else true


func _put(p: Vector2, key: String, scale: float, flip: bool) -> void:
	var sz: Vector2 = _size[key] * scale
	var ck := Vector2i((p / CHUNK).floor())
	if not _chunks.has(ck):
		_chunks[ck] = {}
	var b: Dictionary = _chunks[ck]
	var yk := int(p.y * 4.0)
	if not b.has(yk):
		b[yk] = []
	b[yk].append([p, sz * Vector2(-1.0 if flip else 1.0, 1.0), _rects[key]])
	built_count += 1


## One settlement: a grid of streets bent by noise, plazas cut out of it, and buildings
## along both sides of every street, filled from the centre outwards.
func _plan(i: int, rng: RandomNumberGenerator) -> void:
	var s: Dictionary = world.settlements[i]
	rng.seed = int(s["id"]) * 7349 + 11
	var role: String = s.get("role", "village")
	var people: Dictionary = _peoples.get(s.get("faction", ""), _peoples["torc"])
	var n := _count(i)
	wanted_count += n
	var r := _radius(i)
	var c: Vector2 = s["pos"]
	var town := role == "town"

	# The street grid runs along the main road out of the settlement.
	var roads := _roads_near(c, world.hex.unit)
	var theta: float = roads[0] if not roads.is_empty() else rng.randf() * PI
	var u := Vector2.from_angle(theta)
	var v := u.orthogonal()
	var noise := FastNoiseLite.new()
	noise.seed = int(s["id"])
	noise.frequency = 1.0 / (r * (0.5 if town else 0.35) + 1.0)
	var warp := ROW * (0.6 if town else 1.4)
	var cross := 7 if town else 5 # plots between cross streets
	var gardens := 0.05 if town else 0.3 # share of plots left empty in villages

	# Plazas: the centre, and in towns more around it.
	var plaza_r := PLOT * (2.5 if role == "village" else 4.5)
	var plazas: Array[Vector2] = [c]
	if town:
		for k in int(r / 4.0):
			plazas.append(c + Vector2.from_angle(rng.randf() * TAU) * r * rng.randf_range(0.35, 0.7))

	# Landmarks on the north side of each plaza; a castle's keep in its middle.
	var blocked: Array[Vector2] = []
	for k in plazas.size():
		if k == 0 and role == "castle":
			var keep := _fort_sprite(people["keep"], rng)
			_put(c + Vector2(0, plaza_r * 0.4), keep, 1.5, rng.randf() < 0.5)
			n -= 1
			for t in rng.randi_range(2, 4):
				var tw := _fort_sprite(people["tower"], rng)
				var tp := c + Vector2.from_angle(rng.randf() * TAU) * plaza_r * 0.9
				_put(tp, tw, 1.0, false)
				blocked.append(tp)
				n -= 1
			continue
		var marks := 1 + (mini(n / 1500, 2) if town else 0)
		for m in marks:
			var key := _pick(people["landmark"], rng)
			var lp: Vector2 = plazas[k] + Vector2.from_angle(-PI / 2 + (m - (marks - 1) * 0.5) * 0.8) * plaza_r * 0.75
			if _free(lp, i, _size[key]):
				_put(lp, key, 1.2, rng.randf() < 0.5)
				blocked.append(lp)
				n -= 1

	# Every plot: grid position, bent, then keyed by distance (wobbly outline).
	var reach := int(ceil(r * 1.35 / PLOT)) + 2
	var rows := int(ceil(r * 1.35 / ROW)) + 2
	var pts := PackedVector2Array()
	var keys := PackedInt64Array()
	for row in range(-rows, rows + 1):
		for x in range(-reach, reach + 1):
			if posmod(x, cross) == 0:
				continue # a cross street
			for side: float in [-1.0, 1.0]:
				var g := u * (x * PLOT) + v * (row * ROW + side * (STREET + DEPTH * 0.5))
				var w := Vector2(noise.get_noise_2dv(g), noise.get_noise_2dv(g + Vector2(97.0, 31.0))) * warp
				var p := c + g + w
				var d := p.distance_to(c) * (1.0 + 0.35 * noise.get_noise_2dv(g * 0.5 + Vector2(13.0, 7.0)))
				if d > r * 1.3:
					continue
				keys.append(int(d * 4096.0) * 4194304 + pts.size())
				pts.append(p)
	keys.sort()

	var has_town: bool = people.has("townhouse")
	var block_r2 := pow(PLOT * 1.6, 2)
	for kk in keys:
		if n <= 0:
			break
		var p := pts[kk % 4194304]
		if rng.randf() < gardens:
			continue
		if _too_near_plaza(p, plazas, plaza_r):
			continue
		var near := false
		for q in blocked:
			if p.distance_squared_to(q) < block_r2:
				near = true
				break
		if near:
			continue
		var key: String
		var d := float(kk / 4194304) / 4096.0
		if rng.randf() < 0.18:
			key = _pick(people["small"], rng)
		elif town and has_town and d < r * 0.5:
			key = _pick(people["townhouse"], rng)
		else:
			key = _pick(people["house"], rng)
		if not _free(p, i, _size[key]):
			continue
		_put(p, key, rng.randf_range(0.92, 1.08), rng.randf() < 0.5)
		n -= 1


func _too_near_plaza(p: Vector2, plazas: Array[Vector2], pr: float) -> bool:
	for q in plazas:
		if p.distance_squared_to(q) < pr * pr:
			return true
	return false


## Directions of the roads leaving a point, from the road network's drawn lines.
func _roads_near(c: Vector2, reach: float) -> Array[float]:
	var out: Array[float] = []
	if _road_lines.is_empty():
		_road_lines = world.roads.polylines()
	for line in _road_lines:
		if line.size() < 2:
			continue
		for end in [0, line.size() - 1]:
			if line[end].distance_to(c) < reach:
				var other := line[mini(line.size() - 1, 6)] if end == 0 else line[maxi(0, line.size() - 7)]
				var a := (other - c).angle()
				var dup := false
				for d in out:
					if absf(angle_difference(a, d)) < 0.5:
						dup = true
				if not dup:
					out.append(a)
	return out


var _road_lines: Array[PackedVector2Array] = []
var _river_lines: Array[PackedVector2Array] = []

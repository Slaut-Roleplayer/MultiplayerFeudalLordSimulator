class_name SymbolLayer
extends MultiMeshInstance2D
## Forests and mountains drawn as ink symbols (Kenney's Cartography Pack, CC0), scattered over
## their hexes with noise: thick woods, clearings, lone trees on the plains. Drawn from the top
## of the map down, so each symbol hides the ones behind it and trees stack into a forest.

const ATLAS := "res://assets/map_symbols/symbols.png"
const ATLAS_JSON := "res://assets/map_symbols/symbols.json"

const TREE_SCALE := 0.038 # world px per atlas px
const MOUNTAIN_SCALE := 0.11
const MOUNTAIN_COST := 5.0 # hexes at least this rough get mountains
const SPREAD := 0.62 # how far from its hex centre a symbol may stand, in hex widths

## Per biome: symbols per hex in a full stand, and which symbols with what weight.
const FLORA := {
	5: [0.35, {"treePine": 1}], # tundra
	6: [14.0, {"treePine": 3, "treePineLarge": 3, "treePines": 1, "treePineTallLow": 1}], # taiga
	8: [12.0, {"treeRound": 5, "bush": 1, "treePineLarge": 1, "treePine": 1}], # temperate forest
	9: [15.0, {"treePineTall": 2, "treePineTallLarge": 1, "treePineLarge": 2, "treeRound": 1}], # temperate rainforest
	10: [0.25, {"treeRound": 2, "bush": 1}], # grassland
	14: [1.2, {"bush": 3, "treeRound": 1}], # scrubland
	15: [0.9, {"treeRound": 1, "bush": 2}], # savanna
	16: [12.0, {"palm": 2, "treeRound": 3, "bush": 1, "palmLarge": 1}], # tropical forest
	17: [16.0, {"palmLarge": 2, "palm": 2, "treeRound": 3, "bush": 1}], # jungle
	19: [0.6, {"treePine": 2, "treePineLarge": 1}], # alpine meadow
}
const ROUND_TREES := 5

const ROCKS := {"rocksMountain": 2, "rocksA": 2, "rocksB": 2, "rocks": 1, "rocksTall": 1}

signal built

var world: WorldData
var is_built := false
var _task := -1
var painted: PaintedMap
var _river_cells := {} # Vector2i(2 px cells) -> true where a river runs
const RIVER_CELL := 2.0
var _rects := {} # symbol -> Rect2 in UV
var _px := {} # symbol -> size in atlas px


var buildings: BuildingLayer


func setup(p_world: WorldData, rivers: RiverLayer, p_buildings: BuildingLayer) -> void:
	world = p_world
	painted = PaintedMap.new(world)
	for r in rivers.rivers:
		for p in r["points"]:
			_river_cells[Vector2i((p / RIVER_CELL).floor())] = true
	buildings = p_buildings
	buildings.setup(world, painted, rivers)
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ATLAS_JSON))
	var size := Vector2(meta["size"][0], meta["size"][1])
	for name in meta["symbols"]:
		var r: Array = meta["symbols"][name]
		_rects[name] = Rect2(Vector2(r[0], r[1]) / size, Vector2(r[2], r[3]) / size)
		_px[name] = Vector2(r[2], r[3])
	var img: Image = (load(ATLAS) as Texture2D).get_image()
	img.decompress()
	img.generate_mipmaps()
	texture = ImageTexture.create_from_image(img)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var mat := ShaderMaterial.new()
	mat.shader = load("res://src/campaign/symbols.gdshader")
	material = mat
	# Scattering a quarter of a million symbols takes a few seconds: do it off the main thread,
	# the map shows them as soon as they are ready.
	_task = WorkerThreadPool.add_task(_build_async)


func _pick(table: Dictionary, r: float) -> String:
	var total := 0.0
	for k in table:
		total += table[k]
	var x := r * total
	var pick: String = table.keys()[0]
	for k in table:
		x -= table[k]
		if x <= 0.0:
			pick = k
			break
	if pick == "treeRound":
		pick = "treeRound%d" % (1 + int(fract_hash(r * 977.0) * ROUND_TREES))
	return pick


static func fract_hash(x: float) -> float:
	return x - floorf(x)


## Is there a river within about one cell of p?
func _on_river(p: Vector2) -> bool:
	var c := Vector2i((p / RIVER_CELL).floor())
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if _river_cells.has(c + Vector2i(dx, dy)):
				return true
	return false


## Near water, ask the painted map rather than the hex grid: the coast wanders.
func _on_land(p: Vector2, margin: float) -> bool:
	var h := world.hex.id_at(p)
	if h < 0:
		return false
	if not _coastal.has(h):
		return world.terrain[h] > 0.0
	return painted.land_around(p, margin) if margin > 0.0 else not painted.water_at(p)


var _coastal := {}


func _add(buckets: Dictionary, p: Vector2, name: String, sc: float, flip: float, tint: Color) -> void:
	var key := int(p.y * 2.0)
	if not buckets.has(key):
		buckets[key] = []
	buckets[key].append([p, _px[name] * sc * Vector2(flip, 1), _rects[name], tint])


func _build_async() -> void:
	buildings.layout()
	var t0 := Time.get_ticks_msec()
	var buf := _build()
	print("map symbols: %d in %d ms" % [buf.size() / 16, Time.get_ticks_msec() - t0])
	_finish.call_deferred(buf)


func _finish(buf: PackedFloat32Array) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = quad()
	mm.instance_count = buf.size() / 16
	mm.buffer = buf
	multimesh = mm
	buildings.make_meshes()
	WorkerThreadPool.wait_for_task_completion(_task)
	is_built = true
	built.emit()


func _exit_tree() -> void:
	if _task >= 0 and not is_built:
		WorkerThreadPool.wait_for_task_completion(_task)


func _build() -> PackedFloat32Array:
	var hx := world.hex
	var hex_w := hx.squash * hx.unit
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = 1259
	noise.frequency = 1.0 / (3.5 * hex_w)
	noise.fractal_octaves = 3
	# Bucket by the symbol's foot (half-pixel rows), then lay them out top to bottom.
	for i in hx.count():
		if world.water[i] > 0:
			for n in hx.neighbours(i):
				_coastal[n] = true
			_coastal[i] = true
	var buckets := {}
	var rng := RandomNumberGenerator.new()
	for i in hx.count():
		if world.terrain[i] <= 0.0:
			continue
		var b := int(world.biome[i])
		var cost := float(world.costs[i]) / 10.0
		rng.seed = i * 7919 + 17
		var c := hx.centre(i)
		var jobs := []
		if cost >= MOUNTAIN_COST or b == 20:
			jobs.append([ROCKS, 0.45 + (0.15 if cost >= 10.0 else 0.0), MOUNTAIN_SCALE, true])
		elif FLORA.has(b):
			jobs.append([FLORA[b][1], FLORA[b][0], TREE_SCALE, false])
		for job in jobs:
			var count: float = job[1]
			var tries := int(ceil(count * 1.8))
			for t in tries:
				var p := c + Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1) * 1.3) * SPREAD * hex_w
				var n := noise.get_noise_2dv(p) # -1..1: woods thicken and thin out
				var keep := count / tries * (1.0 if job[3] else smoothstep(-0.3, 0.2, n) * 1.4)
				if rng.randf() > keep:
					continue
				if not _on_land(p, 0.0):
					continue
				var h := hx.id_at(p)
				if buildings.in_town(p):
					continue
				var name := _pick(job[0], rng.randf())
				var sc: float = job[2] * rng.randf_range(0.85, 1.15)
				if job[3]:
					sc *= clampf(0.8 + world.terrain[h] / 40.0, 0.8, 1.2) # the rougher, the bigger
				var flip := -1.0 if rng.randf() < 0.5 else 1.0
				_add(buckets, p, name, sc, flip, _tint(h, job[3]))
	var keys := buckets.keys()
	keys.sort()
	var total := 0
	for k in keys:
		total += buckets[k].size()
	# the multimesh's own layout: 2D transform (8 floats), colour (4), custom (4)
	var buf := PackedFloat32Array()
	buf.resize(total * 16)
	var o := 0
	for k in keys:
		for s in buckets[k]:
			var sz: Vector2 = s[1]
			var p: Vector2 = s[0]
			var r: Rect2 = s[2]
			var c: Color = s[3]
			buf[o] = sz.x
			buf[o + 3] = p.x
			buf[o + 5] = sz.y
			buf[o + 7] = p.y
			buf[o + 8] = c.r
			buf[o + 9] = c.g
			buf[o + 10] = c.b
			buf[o + 11] = 1.0
			buf[o + 12] = r.position.x
			buf[o + 13] = r.position.y
			buf[o + 14] = r.size.x
			buf[o + 15] = r.size.y
			o += 16
	return buf


## The symbol's inside takes the land's colour, a little lighter, so it reads as drawn on the map.
func _tint(h: int, rock: bool) -> Color:
	var b := int(world.biome[h])
	var base: Color = MapLayer.PALETTE[b]
	if rock:
		if b == 20 or b == 4:
			return Color(0.86, 0.87, 0.88)
		return base.lerp(Color(0.92, 0.88, 0.80), 0.45)
	return base.lerp(Color.WHITE, 0.12)


## A unit quad standing on its foot: x from -0.5 to 0.5, y from -1 to 0.
static func quad() -> ArrayMesh:
	var verts := PackedVector2Array([Vector2(-0.5, -1), Vector2(0.5, -1), Vector2(0.5, 0), Vector2(-0.5, 0)])
	var uvs := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m

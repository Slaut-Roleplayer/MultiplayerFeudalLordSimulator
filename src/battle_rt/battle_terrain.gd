class_name BattleTerrain
extends RefCounted
## The ground of a real-time battle (RTSim): heights, woods and marsh on a grid of cells over
## the field, generated for a kind of ground (realtime.json "fields": plain, steppe, dunes,
## scrub, forest, marsh, snow...) from a seed, so the same place gives the same field. Heights
## are in metres; the field is in pixels (metres_per_px).

const PATH := "res://data/battle/realtime.json"

var kind := "plain"
var cell := 10.0 # px per cell
var cols := 0
var rows := 0
var size := Vector2.ZERO
var height := PackedFloat32Array() # metres, per cell
var trees := PackedByteArray() # 1 where a cell is wooded
var marsh := PackedByteArray() # 1 where a cell is marsh
var siege: SiegeField # a besieged settlement on this field, if any
var lone: Array[int] = [] # cells of lone trees on open ground (wooded cells, with a tree drawn)
var spec := {} # the kind's parameters
var m_per_px := 0.5
var seed := 0
var rough := false # hilly ground (the map's hex is rough)
var river := 0 # the map's river class through the field (0: none)
var water := PackedByteArray() # per cell: 1 deep water, 2 a ford
var river_x := PackedFloat32Array() # per row of cells: where the river's middle runs
var water_level := PackedFloat32Array() # per row of cells: the river's surface, metres
var river_width := 0.0
var fords: Array[float] = [] # where across the field (y) each ford is


static func fields() -> Dictionary:
	return RTSim.rules()["fields"]


## The kind of ground for a place on the world map: by its biome, hillier where it is rough,
## and the class of the river through it (0: none): [kind, rough, river].
static func kind_at(world: WorldData, p: Vector2) -> Array:
	var f := fields()
	if world == null:
		return ["plain", false, 0]
	var h := world.hex.id_at(p)
	if h < 0:
		return ["plain", false, 0]
	var k: String = f["biomes"].get(str(int(world.biome[h])), "plain")
	var is_rough := float(world.terrain[h]) >= float(Battle.rules()["terrain"]["rough_cost"])
	return [k, is_rough, int(world.river[h]) if int(world.river[h]) >= 2 else 0]


## A field of `size` px for a kind of ground, from a seed.
static func make(p_kind: String, p_rough: bool, p_size: Vector2, p_seed: int, p_river := 0) -> BattleTerrain:
	var t := BattleTerrain.new()
	t._generate(p_kind, p_rough, p_size, p_seed)
	if p_river > 0:
		t._river(p_river)
	return t


func _generate(p_kind: String, p_rough: bool, p_size: Vector2, p_seed: int) -> void:
	rough = p_rough
	var f := fields()
	seed = p_seed
	kind = p_kind if f["kinds"].has(p_kind) else "plain"
	spec = f["kinds"][kind]
	cell = float(f["cell"])
	m_per_px = float(f["metres_per_px"])
	size = p_size
	cols = int(ceil(size.x / cell)) + 1
	rows = int(ceil(size.y / cell)) + 1
	height.resize(cols * rows)
	var gully_cut := PackedFloat32Array()
	gully_cut.resize(cols * rows)
	trees.resize(cols * rows)
	marsh.resize(cols * rows)
	var relief := float(spec["relief"]) * (float(f["rough_relief"]) if rough else 1.0)
	var hn := FastNoiseLite.new()
	hn.seed = p_seed
	hn.noise_type = FastNoiseLite.TYPE_PERLIN
	hn.frequency = 1.0 / float(spec["scale"])
	hn.fractal_octaves = 3
	var ridged: bool = spec.get("ridged", false)
	var dir := Vector2.from_angle(float(p_seed % 628) / 100.0)
	# hills, their shapes pushed about (warp) so they don't come out round and alike; long
	# ridges (crests with valleys between) and narrow gullies cut into the ground
	var warp := FastNoiseLite.new()
	warp.seed = p_seed + 5
	warp.frequency = 1.0 / (float(spec["scale"]) * 1.5)
	var warp_m := float(spec.get("warp", 0.0)) * float(spec["scale"])
	var rn := FastNoiseLite.new()
	rn.seed = p_seed + 7
	rn.noise_type = FastNoiseLite.TYPE_PERLIN
	rn.frequency = 1.0 / float(spec.get("ridge_scale", 600.0))
	rn.fractal_octaves = 2
	var ridges := float(spec.get("ridges", 0.0))
	var gn := FastNoiseLite.new()
	gn.seed = p_seed + 11
	gn.noise_type = FastNoiseLite.TYPE_PERLIN
	gn.frequency = 1.0 / float(spec.get("gully_scale", 500.0))
	gn.fractal_octaves = 2
	var gully_w := float(spec.get("gully_width", f["gully_width"]))
	# gullies no deeper than gully_depth metres (times rough_gully on rough ground)
	var gully_m := float(spec.get("gully_depth", 0.0)) * (float(f["rough_gully"]) if p_rough else 1.0)
	for y in rows:
		for x in cols:
			var p := Vector2(x, y) * cell
			var v: float
			if ridged:
				# dunes: long ridges across the wind, wobbling
				var along := p.dot(dir)
				var across := p.dot(dir.orthogonal())
				var wob := hn.get_noise_2d(p.x * 0.5, p.y * 0.5) * float(spec["scale"]) * 0.6
				var ph := fposmod((along + wob) / float(spec["scale"]), 1.0)
				# a long gentle windward side, a short steep slip face
				var prof := ph / 0.75 if ph < 0.75 else (1.0 - ph) / 0.25
				v = prof * (0.65 + 0.35 * hn.get_noise_2d(across * 0.4, along * 0.05))
			else:
				var q := p
				if warp_m > 0.0:
					q += Vector2(warp.get_noise_2d(p.x, p.y), warp.get_noise_2d(p.x + 7000.0, p.y - 3000.0)) * warp_m
				v = (hn.get_noise_2d(q.x, q.y) + 1.0) * 0.5
				if ridges > 0.0:
					# crests where the noise crosses 0, rounded on top, valleys between
					var r := rn.get_noise_2d(q.x, q.y) * 2.0
					v = v * (1.0 - ridges) + (1.0 - minf(1.0, r * r)) * ridges
			var cut := 0.0
			if gully_m > 0.0 and not ridged:
				# a gully where its noise crosses 0: deepest on the line, gone gully_width away
				var q2 := p + Vector2(warp.get_noise_2d(p.x, p.y), warp.get_noise_2d(p.x + 7000.0, p.y - 3000.0)) * warp_m
				var g := absf(gn.get_noise_2d(q2.x, q2.y))
				if g < gully_w:
					var t := 1.0 - g / gully_w
					cut = gully_m * t * t * (3.0 - 2.0 * t) # smooth-sided
			height[y * cols + x] = v * relief
			gully_cut[y * cols + x] = cut
	# stretched to the kind's relief, lowest ground at 0; then the gullies cut in, in metres
	var lo := INF
	var hi := -INF
	for v in height:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	if hi > lo:
		for i in height.size():
			height[i] = (height[i] - lo) / (hi - lo) * relief
	for i in height.size():
		height[i] = maxf(0.0, height[i] - gully_cut[i])
	_cover(trees, float(spec.get("trees", 0.0)), float(spec.get("tree_scale", 250.0)), p_seed + 17, false)
	_cover(marsh, float(spec.get("marsh", 0.0)), 300.0, p_seed + 31, true)
	# lone trees on open ground (per hectare): a wooded cell each, drawn with a tree for sure
	var rng := RandomNumberGenerator.new()
	rng.seed = p_seed + 43
	var per_cell := float(spec.get("lone_trees", 0.0)) * cell * cell * m_per_px * m_per_px / 10000.0
	if per_cell > 0.0:
		for i in trees.size():
			if trees[i] == 0 and marsh[i] == 0 and rng.randf() < per_cell:
				trees[i] = 1
				lone.append(i)


## A river from the top edge of the field to the bottom, between the armies, wandering: its
## bed cut into the ground, its banks eased, `fords` places where men can wade across.
func _river(cls: int) -> void:
	var rv: Dictionary = fields()["river"]
	river = cls
	river_width = float(rv["width"].get(str(cls), 30.0))
	water.resize(cols * rows)
	water.fill(0)
	river_x.resize(rows)
	water_level.resize(rows)
	var n := FastNoiseLite.new()
	n.seed = seed + 77
	n.frequency = 1.0 / 900.0
	n.fractal_octaves = 2
	var rng := RandomNumberGenerator.new()
	rng.seed = seed + 78
	fords.clear()
	var nf := int(rv["fords"])
	for i in nf:
		fords.append(size.y * (i + 1) / (nf + 1) + rng.randf_range(-150.0, 150.0))
	var half := river_width * 0.5
	var bank := 12.0 # metres over which the banks slope down to the water
	var fw := float(rv["ford_width"]) * 0.5
	for y in rows:
		var py := y * cell
		var cx := size.x * 0.5 + n.get_noise_1d(py) * float(rv["wander"])
		river_x[y] = cx
		# the water stands a little under the lower bank
		var lowest := minf(height_at(Vector2(cx - half - bank, py)), height_at(Vector2(cx + half + bank, py)))
		var level := lowest - 0.8
		water_level[y] = level
		var ford := false
		for fy in fords:
			if absf(py - fy) < fw:
				ford = true
		for x in cols:
			var d := absf(x * cell - cx)
			var i := y * cols + x
			if d < half:
				height[i] = level - (0.4 if ford else float(rv["depth"]))
				water[i] = 2 if ford else 1
				trees[i] = 0
				marsh[i] = 0
			elif d < half + bank:
				height[i] = minf(height[i], lerpf(level + 0.2, height[i], (d - half) / bank))


## Where the river's middle runs at a height y across the field.
func river_at(y: float) -> float:
	var fy := clampf(y / cell, 0.0, rows - 1.001)
	return lerpf(river_x[int(fy)], river_x[int(fy) + 1], fy - int(fy))


func deep(p: Vector2) -> bool:
	return river > 0 and water[_idx(p)] == 1


func at_ford(p: Vector2) -> bool:
	return river > 0 and water[_idx(p)] == 2


## Whether going from a to b crosses the river.
func crosses(a: Vector2, b: Vector2) -> bool:
	return river > 0 and signf(a.x - river_at(a.y)) != signf(b.x - river_at(b.y))


## The ford to take from a to b: the one that makes the way shortest.
func ford_between(a: Vector2, b: Vector2) -> Vector2:
	var best := b
	var bd := INF
	for fy in fords:
		var f := Vector2(river_at(fy), fy)
		var d := a.distance_to(f) + f.distance_to(b)
		if d < bd:
			bd = d
			best = f
	return best


## Marks `share` of the cells, in clumps (noise above its quantile); marsh keeps to low ground.
func _cover(into: PackedByteArray, share: float, scale: float, seed: int, low: bool) -> void:
	into.fill(0)
	if share <= 0.0:
		return
	var n := FastNoiseLite.new()
	n.seed = seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n.frequency = 1.0 / scale
	n.fractal_octaves = 3
	var vals := PackedFloat32Array()
	vals.resize(cols * rows)
	var top := 0.001
	for i in height.size():
		top = maxf(top, height[i])
	for y in rows:
		for x in cols:
			var i := y * cols + x
			var v := n.get_noise_2d(x * cell, y * cell)
			if low:
				v -= height[i] / top * 0.6
			vals[i] = v
	var sorted := vals.duplicate()
	sorted.sort()
	var cut := sorted[clampi(int((1.0 - share) * sorted.size()), 0, sorted.size() - 1)]
	for i in vals.size():
		into[i] = 1 if vals[i] > cut else 0


## A cover's share at a point, blended between the four cells around it (soft edges).
func cover_at(cover: PackedByteArray, p: Vector2) -> float:
	var fx := clampf(p.x / cell - 0.5, 0.0, cols - 1.001)
	var fy := clampf(p.y / cell - 0.5, 0.0, rows - 1.001)
	var x := int(fx)
	var y := int(fy)
	var a := lerpf(cover[y * cols + x], cover[y * cols + x + 1], fx - x)
	var b := lerpf(cover[(y + 1) * cols + x], cover[(y + 1) * cols + x + 1], fx - x)
	return lerpf(a, b, fy - y)


func _idx(p: Vector2) -> int:
	var x := clampi(int(p.x / cell), 0, cols - 1)
	var y := clampi(int(p.y / cell), 0, rows - 1)
	return y * cols + x


## Height in metres at a point (between the cells' corners).
func height_at(p: Vector2) -> float:
	var fx := clampf(p.x / cell, 0.0, cols - 1.001)
	var fy := clampf(p.y / cell, 0.0, rows - 1.001)
	var x := int(fx)
	var y := int(fy)
	var tx := fx - x
	var ty := fy - y
	var a := lerpf(height[y * cols + x], height[y * cols + x + 1], tx)
	var b := lerpf(height[(y + 1) * cols + x], height[(y + 1) * cols + x + 1], tx)
	return lerpf(a, b, ty)


func wooded(p: Vector2) -> bool:
	return trees[_idx(p)] == 1


func marshy(p: Vector2) -> bool:
	return marsh[_idx(p)] == 1


## Rise (metres per metre) going from a to b.
func slope(a: Vector2, b: Vector2) -> float:
	var d := a.distance_to(b) * m_per_px
	return (height_at(b) - height_at(a)) / d if d > 0.01 else 0.0


## Whether an eye at a (eye_a metres above the ground) sees a man at b (eye_b above his): no
## ground rises above the line between them, and no more than see_trees wooded cells stand
## on it (the cells of the two ends don't count: a man at a wood's edge sees out).
func sees(a: Vector2, b: Vector2, eye_a: float, eye_b: float) -> bool:
	var f := fields()
	var ha := height_at(a) + eye_a
	var hb := height_at(b) + eye_b
	var d := a.distance_to(b)
	var steps := int(d / cell)
	var woods := 0
	var see_trees := int(f["see_trees"])
	var ia := _idx(a)
	var ib := _idx(b)
	for s in range(1, steps):
		var t := float(s) / steps
		var p := a.lerp(b, t)
		if height_at(p) > lerpf(ha, hb, t):
			return false
		var i := _idx(p)
		if i != ia and i != ib and trees[i] == 1:
			woods += 1
			if woods > see_trees:
				return false
	return true


## The highest open (not wooded, not marsh) point within `radius` of `at` (and inside
## `within`, if given), searched on a grid.
func high_ground(at: Vector2, radius: float, avoid_woods := true, within := Rect2()) -> Vector2:
	var best := at
	var bh := -INF
	var step := cell * 3.0
	var r := int(radius / step)
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var p := at + Vector2(dx, dy) * step
			if p.distance_to(at) > radius or p.x < 30.0 or p.y < 30.0 or p.x > size.x - 30.0 or p.y > size.y - 30.0:
				continue
			if avoid_woods and (wooded(p) or marshy(p)):
				continue
			if within.has_area() and not within.has_point(p):
				continue
			var h := height_at(p) - p.distance_to(at) * 0.002 # nearer wins a tie
			if h > bh:
				bh = h
				best = p
	return best


## The nearest open cell to p (riders keep out of woods), or p.
func open_near(p: Vector2, radius := 200.0) -> Vector2:
	if not wooded(p) and not marshy(p):
		return p
	var best := p
	var bd := INF
	var step := cell * 2.0
	var r := int(radius / step)
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var q := p + Vector2(dx, dy) * step
			if q.x < 0.0 or q.y < 0.0 or q.x > size.x or q.y > size.y or wooded(q) or marshy(q):
				continue
			var d := q.distance_squared_to(p)
			if d < bd:
				bd = d
				best = q
	return best


## The share of the field's cells that are wooded, and its highest and lowest ground.
func summary() -> Dictionary:
	var w := 0
	var lo := INF
	var hi := -INF
	for i in height.size():
		w += trees[i]
		lo = minf(lo, height[i])
		hi = maxf(hi, height[i])
	return {"kind": kind, "woods": float(w) / height.size(), "relief": hi - lo}


## A small picture of the field (minimap, picking screen): heights shaded, woods darker, marsh
## and water.
func preview(w: int) -> ImageTexture:
	var h := int(w * size.y / size.x)
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var lo := INF
	var hi := -INF
	for v in height:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	var base := Color(String(spec.get("colour", "6f7d4a")))
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5) * size.x / w
			var c := base.darkened(0.35 * (1.0 - (height_at(p) - lo) / maxf(1.0, hi - lo)))
			if wooded(p):
				c = c.darkened(0.45)
			if marshy(p):
				c = c.lerp(Color(0.3, 0.4, 0.38), 0.5)
			if river > 0 and water[_idx(p)] > 0:
				c = Color(0.25, 0.4, 0.55) if deep(p) else Color(0.45, 0.55, 0.6)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)

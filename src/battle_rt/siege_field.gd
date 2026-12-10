class_name SiegeField
extends RefCounted
## A besieged settlement on the battle field (data/campaign/sieges.json, docs/sieges.md): its
## rings of defences (walls, palisades, hedges, wagons, water), their gates, its towers, and
## random buildings behind them, laid out on the defender's side of the field and kept on a
## grid of 1 m cells: what stands in each (and how high), and where a man stands up on a wall.
## The battle (RTSim) asks it what blocks a man, where he must go to get in (an open gate, a
## gap, a ladder; else where to work at the defences: ram or hack a gate, raise a ladder, cut
## a hedge or a palisade), how high he stands, and whether a wall stops an arrow or a look.
## Gates broken, gaps cut and ladders raised stay so for the rest of the battle (its clashes).

const FREE := 0
const WALL := 1
const HOUSE := 2
const GATE := 3
const CLIMB := 4
const WALK := 5
const WATER := 6
const RAM_REACH := 60.0 # metres: attackers this near a gate go to the ram rather than a ladder

var spec := {} # what the siege brought: kind, people, culture, ladders, ram, seed
var kind := {} # the kind's entry in sieges.json
var rules := {}
var centre := Vector2.ZERO
var radius := 0.0 # metres from the middle to the edge of the settlement
var line := false # a wall across the field (a pass): inside is beyond line_x
var line_x := 0.0
var rings: Array = [] # outer first: {piece, p, pts (closed but for a line), height, thick, walk_h}
var gates: Array = [] # {ring, pos, n (outwards), out, in, hp, max, open}
var ladders: Array = [] # {ring, pos, out, in, busy}
var ladders_left := 0
var ram := false
var gaps: Array = [] # {ring, pos, out, in}
var cuts := {} # "ring:bin" -> seconds of work put in
var towers: Array = [] # {pos, n, size, up}
var buildings: Array = [] # {pos, size (Vector2), angle, shape, wall, roof (style), hall}
var water := [] # [ring, inner radius offset, width] of a water ring, if any
var sea_behind := false
var fear := 0.0

# the grid: 1 m cells over the settlement and its defences
var origin := Vector2.ZERO
var gw := 0
var gh := 0
var cell := PackedByteArray() # what is there (FREE ... WATER)
var cell_ring := PackedByteArray()
var cell_top := PackedByteArray() # how high it stands, in decimetres (what stops arrows and sight)
var cell_up := PackedByteArray() # where a man stands on it, decimetres up
var cell_depth := PackedByteArray() # inside how many rings
var cell_gate := {} # cell -> gate index

var _rng := RandomNumberGenerator.new()


## Lays out the defences of `p_spec` (RTBattle.siege) on the ground, on side 1's side of a
## field of `field` metres where the armies start `apart` metres apart; shapes the ground
## (flattened inside, a rise, ditches, water), clears trees from it.
static func build(ground: BattleTerrain, p_spec: Dictionary, field: Vector2, apart: float) -> SiegeField:
	var s := SiegeField.new()
	s._build(ground, p_spec, field, apart)
	ground.siege = s
	return s


func _build(ground: BattleTerrain, p_spec: Dictionary, field: Vector2, apart: float) -> void:
	spec = p_spec
	rules = Sieges.rules()
	var kinds: Dictionary = rules["kinds"]
	kind = kinds.get(String(spec.get("kind", "none")), kinds["none"])
	_rng.seed = int(spec.get("seed", 1))
	ladders_left = int(spec.get("ladders", 0))
	ram = bool(spec.get("ram", false))
	fear = float(kind.get("fear", 0.0))
	sea_behind = bool(kind.get("sea_behind", false))
	var rr: Dictionary = rules["radius"]
	# as big as its houses need: people / per_house, each on its plot, at the kind's density
	var houses := float(spec.get("people", 1000)) / float(rr["per_house"])
	var plot := _plot()
	var area := houses * plot * plot / maxf(0.05, float(kind.get("density", 0.5))) * float(rr["extra"])
	var across := clampf(2.0 * sqrt(area / PI), float(rr["min"]), float(rr["max"]))
	if kind.has("size"):
		across = float(kind["size"])
	radius = across * 0.5
	line = kind.get("shape", "ring") == "line"
	var front := field.x * 0.5 + apart * 0.5 # where side 1 would stand in the open
	if line:
		line_x = front - 60.0
		centre = Vector2(line_x + across * 0.5 + 20.0, field.y * 0.5)
	else:
		centre = Vector2(clampf(front + radius * 0.4, front - 200.0, field.x - radius - 120.0), field.y * 0.5 + _rng.randf_range(-120.0, 120.0))
	_make_rings(field)
	_grid(field)
	_raster_rings()
	_make_gates()
	_make_towers()
	_make_buildings()
	_shape_ground(ground, field)


# --- layout ------------------------------------------------------------------------

func _style() -> Dictionary:
	var styles: Dictionary = rules["buildings"]["styles"]
	return styles.get(String(spec.get("culture", "")), styles["_default"])


func _plot() -> float:
	return float(_style().get("plot", rules["buildings"]["plot"]))


func _ring_radius(at: float) -> float:
	# negative and above -1: a share of the radius inside it (an inner fort); else metres
	if at < 0.0 and at > -1.0:
		return radius * (1.0 + at)
	return radius + at


func _make_rings(field: Vector2) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = _rng.randi()
	noise.frequency = 1.3
	var tilt := _rng.randf_range(-0.3, 0.3)
	var pieces: Dictionary = rules["pieces"]
	for spec_r in kind["rings"]:
		var p: Dictionary = pieces[spec_r["piece"]]
		var pts := PackedVector2Array()
		var rad := _ring_radius(float(spec_r["at"]))
		if line:
			pts.append(Vector2(line_x, -5.0))
			pts.append(Vector2(line_x, field.y + 5.0))
		elif kind.get("shape", "ring") == "square":
			var h := rad
			var corners := [Vector2(-h, -h), Vector2(h, -h), Vector2(h, h), Vector2(-h, h)]
			for i in 4:
				var a: Vector2 = corners[i]
				var b: Vector2 = corners[(i + 1) % 4]
				var n := maxi(1, int(a.distance_to(b) / 8.0))
				for j in n:
					pts.append(centre + a.lerp(b, float(j) / n).rotated(tilt))
		else:
			var n := clampi(int(TAU * rad / 8.0), 24, 160)
			for i in n:
				var t := TAU * i / n
				var d := Vector2(cos(t), sin(t))
				var wob := 1.0 + 0.08 * noise.get_noise_2d(d.x, d.y)
				pts.append(centre + d * rad * wob)
		rings.append({"piece": spec_r["piece"], "p": p, "pts": pts, "spec": spec_r, "height": float(p["height"]), "thick": float(p["thick"]),
			"walk_h": float(p.get("walk_height", 0.0)) if p.get("walk", false) else 0.0})
	if kind.has("water") and not rings.is_empty():
		water = [0, 3.0, float(kind["water"])]


## The grid over everything the defences and the settlement cover.
func _grid(field: Vector2) -> void:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for r in rings:
		for p in r["pts"]:
			lo = lo.min(p)
			hi = hi.max(p)
	if rings.is_empty():
		lo = centre - Vector2.ONE * radius
		hi = centre + Vector2.ONE * radius
	if line:
		hi.x = maxf(hi.x, centre.x + radius + 40.0)
	var margin := 40.0 + (float(water[2]) if not water.is_empty() else 0.0)
	lo = (lo - Vector2.ONE * margin).max(Vector2.ZERO)
	hi = (hi + Vector2.ONE * margin).min(field)
	origin = lo.floor()
	gw = int(ceil(hi.x - origin.x))
	gh = int(ceil(hi.y - origin.y))
	var n := gw * gh
	cell.resize(n)
	cell_ring.resize(n)
	cell_top.resize(n)
	cell_up.resize(n)
	cell_depth.resize(n)
	# inside how many rings: each ring's spans, row by row
	for ri in rings.size():
		var pts: PackedVector2Array = rings[ri]["pts"]
		for y in gh:
			var py := origin.y + y + 0.5
			if line:
				for x in gw:
					if origin.x + x + 0.5 > line_x:
						cell_depth[y * gw + x] += 1
				continue
			var xs := []
			for i in pts.size():
				var a := pts[i]
				var b := pts[(i + 1) % pts.size()]
				if (a.y <= py and b.y > py) or (b.y <= py and a.y > py):
					xs.append(a.x + (py - a.y) / (b.y - a.y) * (b.x - a.x))
			xs.sort()
			for k in range(0, xs.size() - 1, 2):
				var x0 := clampi(int(ceil(float(xs[k]) - origin.x - 0.5)), 0, gw)
				var x1 := clampi(int(floor(float(xs[k + 1]) - origin.x - 0.5)), -1, gw - 1)
				for x in range(x0, x1 + 1):
					cell_depth[y * gw + x] += 1


func idx(p: Vector2) -> int:
	var x := int(p.x - origin.x)
	var y := int(p.y - origin.y)
	if x < 0 or y < 0 or x >= gw or y >= gh:
		return -1
	return y * gw + x


func at_cell(i: int) -> Vector2:
	return origin + Vector2(i % gw, i / gw) + Vector2(0.5, 0.5)


## Each ring drawn onto the grid: its body (WALL, or CLIMB for what can be clambered over), and
## inside it the walk along its top where it has one; water outside where the kind has it.
func _raster_rings() -> void:
	for ri in rings.size():
		var r: Dictionary = rings[ri]
		var pts: PackedVector2Array = r["pts"]
		var half := float(r["thick"]) * 0.5
		var walk_w := 2.5 if float(r["walk_h"]) > 0.0 else 0.0
		var climb: bool = r["p"].get("climb", 0.0) > 0.0
		var segs := pts.size() - (1 if line else 0)
		for i in segs:
			var a := pts[i]
			var b := pts[(i + 1) % pts.size()]
			var lo := a.min(b) - Vector2.ONE * (half + walk_w + 1.0)
			var hi := a.max(b) + Vector2.ONE * (half + walk_w + 1.0)
			for y in range(maxi(0, int(lo.y - origin.y)), mini(gh, int(hi.y - origin.y) + 1)):
				for x in range(maxi(0, int(lo.x - origin.x)), mini(gw, int(hi.x - origin.x) + 1)):
					var c := origin + Vector2(x + 0.5, y + 0.5)
					var q := Geometry2D.get_closest_point_to_segment(c, a, b)
					var d := c.distance_to(q)
					var i_c := y * gw + x
					if d <= half:
						cell[i_c] = CLIMB if climb else WALL
						cell_ring[i_c] = ri
						cell_top[i_c] = clampi(int(float(r["height"]) * 10.0), 0, 255)
						cell_up[i_c] = clampi(int(float(r["walk_h"]) * 10.0), 0, 255) if climb else 0
					elif walk_w > 0.0 and d <= half + walk_w and _inside_of(ri, c) and cell[i_c] == FREE:
						cell[i_c] = WALK
						cell_ring[i_c] = ri
						cell_up[i_c] = clampi(int(float(r["walk_h"]) * 10.0), 0, 255)
						cell_top[i_c] = cell_up[i_c]
	if not water.is_empty():
		for i in cell.size():
			if cell[i] != FREE or cell_depth[i] > 0:
				continue
			var d := _dist_to_ring(0, at_cell(i))
			if d >= float(water[1]) and d <= float(water[1]) + float(water[2]):
				cell[i] = WATER


## Whether a point lies inside ring ri (by the depth grid where it can).
func _inside_of(ri: int, p: Vector2) -> bool:
	if line:
		return p.x > line_x
	return Geometry2D.is_point_in_polygon(p, rings[ri]["pts"])


func _dist_to_ring(ri: int, p: Vector2) -> float:
	var pts: PackedVector2Array = rings[ri]["pts"]
	var best := INF
	var segs := pts.size() - (1 if line else 0)
	for i in segs:
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, pts[i], pts[(i + 1) % pts.size()])))
	return best


## The nearest point of ring ri's line to p, and the way out there.
func nearest_on(ri: int, p: Vector2) -> Array:
	var pts: PackedVector2Array = rings[ri]["pts"]
	var best := INF
	var at := p
	var n := Vector2.LEFT
	var segs := pts.size() - (1 if line else 0)
	for i in segs:
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var q := Geometry2D.get_closest_point_to_segment(p, a, b)
		var d := p.distance_squared_to(q)
		if d < best:
			best = d
			at = q
			var t := (b - a).normalized()
			n = Vector2(t.y, -t.x)
	# outwards: away from the inside
	if _inside_of(ri, at + n * 2.0) and not _inside_of(ri, at - n * 2.0):
		n = -n
	return [at, n]


## Gates: the first in each ring faces the attackers (west), the others spread round it.
func _make_gates() -> void:
	var g: Dictionary = rules["gate"]
	for ri in rings.size():
		var r: Dictionary = rings[ri]
		var count := int(r["spec"].get("gates", 0))
		var hp := float(g["hp"].get(r["piece"], 0.0))
		for k in count:
			var ang := PI + _rng.randf_range(-0.35, 0.35) + TAU * k / maxi(1, count)
			var probe := centre + Vector2.from_angle(ang) * (radius * 3.0 + 50.0)
			if line:
				probe = Vector2(line_x - 50.0, centre.y + (k - (count - 1) * 0.5) * 200.0)
			var on := nearest_on(ri, probe)
			var pos: Vector2 = on[0]
			var n: Vector2 = on[1]
			var half := float(r["thick"]) * 0.5
			var gate := {"ring": ri, "pos": pos, "n": n, "out": pos + n * (half + 3.0), "in": pos - n * (half + 4.0),
				"hp": hp, "max": hp, "open": hp <= 0.0, "width": float(g["width"])}
			var gi := gates.size()
			gates.append(gate)
			# its cells: across the ring's body, gate-wide
			var along := Vector2(-n.y, n.x)
			for y in range(-int(half) - 2, int(half) + 3):
				for x in range(-int(float(g["width"]) * 0.5) - 1, int(float(g["width"]) * 0.5) + 2):
					var c := pos + n * float(y) + along * float(x)
					var i := idx(c)
					if i < 0 or (cell[i] != WALL and cell[i] != CLIMB):
						continue
					if absf((c - pos).dot(along)) > float(g["width"]) * 0.5:
						continue
					if gate["open"]:
						cell[i] = FREE
						cell_top[i] = 0
					else:
						cell[i] = GATE
						cell_gate[i] = gi
			if gate["open"]:
				gaps.append({"ring": ri, "pos": pos, "out": gate["out"], "in": gate["in"]})
		if not water.is_empty() and ri == 0:
			# a causeway through the water, out from each gate
			for gate in gates:
				if int(gate["ring"]) != 0:
					continue
				# every half metre, so no cell is skipped on a slant
				for step in range(0, int((float(water[1]) + float(water[2]) + 6.0) * 2.0)):
					for w in range(-6, 7):
						var c: Vector2 = gate["pos"] + gate["n"] * (step * 0.5) + Vector2(-gate["n"].y, gate["n"].x) * (w * 0.5)
						var i := idx(c)
						if i >= 0 and cell[i] == WATER:
							cell[i] = FREE


## Towers: stands for archers along the outer ring, away from the gates, higher than its walk.
func _make_towers() -> void:
	var count := int(kind.get("towers", 0))
	if count <= 0 or rings.is_empty():
		return
	var r: Dictionary = rings[0]
	var pts: PackedVector2Array = r["pts"]
	var segs := pts.size() - (1 if line else 0)
	# candidate spots spread round the ring; those near a gate are skipped
	for k in count * 3:
		if towers.size() >= count:
			break
		var t := (k / 3 + (k % 3) * 0.17 + 0.5) / count
		var i := int(t * segs) % segs
		var pos := pts[i].lerp(pts[(i + 1) % pts.size()], 0.5)
		if line:
			pos = Vector2(line_x, pts[0].y + (pts[1].y - pts[0].y) * (float(towers.size()) + 1.0) / (count + 1))
		var near_gate := false
		for gate in gates:
			if (gate["pos"] as Vector2).distance_to(pos) < 15.0:
				near_gate = true
		for tw in towers:
			if (tw["pos"] as Vector2).distance_to(pos) < 20.0:
				near_gate = true
		if near_gate:
			continue
		var on := nearest_on(0, pos)
		var n: Vector2 = on[1]
		var up := maxf(float(r["walk_h"]), 2.0) + 3.0
		var size := 6.0
		var c0: Vector2 = (on[0] as Vector2) - n * (float(r["thick"]) * 0.5 + size * 0.5)
		towers.append({"pos": c0, "n": n, "size": size, "up": up})
		var along := Vector2(-n.y, n.x)
		for y in range(-3, 4):
			for x in range(-3, 4):
				var c := c0 + n * float(y) + along * float(x)
				var ci := idx(c)
				if ci >= 0 and cell[ci] != GATE and cell[ci] != WALL:
					cell[ci] = WALK
					cell_up[ci] = clampi(int(up * 10.0), 0, 255)
					cell_top[ci] = clampi(int((up + 1.5) * 10.0), 0, 255)
					cell_ring[ci] = 0


## Buildings behind the defences: plots on a grid turned at random, built on by the kind's
## density, leaving lanes from the gates to the middle and a square in the middle.
func _make_buildings() -> void:
	var b: Dictionary = rules["buildings"]
	var style := _style()
	var plot := _plot()
	var density := float(kind.get("density", 0.3))
	var angle := _rng.randf_range(0.0, PI * 0.5)
	var u := Vector2.from_angle(angle)
	var v := Vector2(-u.y, u.x)
	var extent := radius + 10.0
	var cands := []
	var n := int(extent * 2.0 / plot) + 1
	for j in n:
		for i in n:
			# a little off the grid, so no rows show
			var c := centre + u * ((i - n * 0.5) * plot + _rng.randf_range(-1.0, 1.0)) + v * ((j - n * 0.5) * plot + _rng.randf_range(-1.0, 1.0))
			var ci := idx(c)
			if ci < 0 or cell[ci] != FREE:
				continue
			if not rings.is_empty() and int(cell_depth[ci]) < 1:
				continue
			if rings.is_empty() and c.distance_to(centre) > radius:
				continue
			if line and (c.x < line_x + 15.0 or absf(c.y - centre.y) > radius * 1.5):
				continue
			if c.distance_to(centre) < 10.0:
				continue # the square
			var clear := true
			for ri in rings.size():
				if _dist_to_ring(ri, c) < 6.0:
					clear = false
					break
			for gate in gates:
				if Geometry2D.get_closest_point_to_segment(c, gate["in"], centre).distance_to(c) < 4.0:
					clear = false
			if clear and _rng.randf() < density:
				cands.append(c)
	Gender.shuffle(cands, _rng)
	for c in cands.slice(0, int(b["most"])):
		var hall := _rng.randf() < 0.05
		var s := _rng.randf_range(float(style["size"][0]), float(style["size"][1])) * (1.5 if hall else 1.0)
		var size := Vector2(s, s)
		match style["shape"]:
			"long":
				size = Vector2(s, clampf(s * 0.4, 3.5, 6.0))
			"square":
				size = Vector2(s, s * _rng.randf_range(0.7, 1.0))
		var room := plot - 1.5
		size = size.min(Vector2(room * (1.25 if style["shape"] == "long" else 1.0), room) * (1.5 if hall else 1.0))
		var bd := {"pos": c, "size": size, "angle": angle + (PI * 0.5 if style["shape"] != "long" and _rng.randf() < 0.5 else 0.0) + _rng.randf_range(-0.15, 0.15), "shape": style["shape"], "roof": style["roof"], "wall": float(b["wall"]), "hall": hall}
		buildings.append(bd)
		_raster_building(bd)


func _raster_building(bd: Dictionary) -> void:
	var c: Vector2 = bd["pos"]
	var size: Vector2 = bd["size"]
	var u := Vector2.from_angle(float(bd["angle"]))
	var v := Vector2(-u.y, u.x)
	var reach := size.length() * 0.5 + 1.0
	var top := clampi(int((float(bd["wall"]) + minf(bd["size"].x, bd["size"].y) * 0.35) * 10.0), 0, 255)
	for y in range(int(c.y - reach - origin.y), int(c.y + reach - origin.y) + 1):
		for x in range(int(c.x - reach - origin.x), int(c.x + reach - origin.x) + 1):
			if x < 0 or y < 0 or x >= gw or y >= gh:
				continue
			var p := origin + Vector2(x + 0.5, y + 0.5) - c
			var inside := false
			if bd["shape"] == "round":
				inside = p.length() <= size.x * 0.5
			else:
				inside = absf(p.dot(u)) <= size.x * 0.5 and absf(p.dot(v)) <= size.y * 0.5
			var i := y * gw + x
			if inside and cell[i] == FREE:
				cell[i] = HOUSE
				cell_top[i] = top


## The ground: level inside (raised by the kind's rise, falling away outside), ditches dug
## before the rings that have them, the water ring lowered, no trees on or in the defences;
## in a pass, the mountains either side.
func _shape_ground(ground: BattleTerrain, field: Vector2) -> void:
	var h0 := ground.height_at(centre)
	var rise := float(kind.get("rise", 0.0))
	var reach := radius + 60.0 + (float(water[2]) if not water.is_empty() else 0.0)
	for y in ground.rows:
		for x in ground.cols:
			var p := Vector2(x, y) * ground.cell
			var i := y * ground.cols + x
			if line:
				var off := absf(p.y - centre.y)
				var k := clampf((off - 220.0) / 500.0, 0.0, 1.0)
				ground.height[i] += 160.0 * k * k
				if p.x > line_x - 30.0 and p.x < line_x + radius * 2.0 + 60.0 and off < 260.0:
					ground.trees[i] = 0
				continue
			var d := p.distance_to(centre)
			if d > reach + 140.0:
				continue
			var si := idx(p)
			var inside := si >= 0 and cell_depth[si] > 0
			var edge := 0.0
			if not rings.is_empty():
				edge = 0.0 if inside else _dist_to_ring(0, p)
			else:
				edge = maxf(0.0, d - radius)
			# level within, the rise falling away over 120 m outside
			var fall := clampf(edge / 120.0, 0.0, 1.0)
			var level := h0 + rise
			var t := 1.0 - fall * fall * (3.0 - 2.0 * fall)
			ground.height[i] = lerpf(ground.height[i], level, t)
			if d < reach + 20.0:
				ground.trees[i] = 0
				ground.marsh[i] = 0
			# ditches: just outside a ring that has one
			for ri in rings.size():
				var dt: Array = rings[ri]["spec"].get("ditch", [])
				if dt.is_empty() or inside and ri == 0:
					continue
				var dd := _dist_to_ring(ri, p)
				var half := float(rings[ri]["thick"]) * 0.5
				if not _inside_of(ri, p) and dd > half and dd < half + float(dt[0]) + 2.5:
					ground.height[i] -= float(dt[1])
			if not water.is_empty() and not inside:
				var dw := _dist_to_ring(0, p)
				if dw >= float(water[1]) and dw <= float(water[1]) + float(water[2]):
					ground.height[i] -= 2.5
	if sea_behind:
		for y in ground.rows:
			for x in ground.cols:
				var p := Vector2(x, y) * ground.cell
				if p.x > centre.x + radius * 0.6:
					var i := y * ground.cols + x
					ground.height[i] = minf(ground.height[i], h0 - 4.0)
					ground.trees[i] = 0
	if line:
		pass


# --- what the battle asks ----------------------------------------------------------

## Blocks a man: a wall, a building, a closed gate, the water.
func blocked(p: Vector2) -> bool:
	var i := idx(p)
	if i < 0:
		return false
	var k := cell[i]
	return k == WALL or k == HOUSE or k == GATE or k == WATER


## How high a man stands here: on a wall's walk, a tower, a wagon.
func up_at(p: Vector2) -> float:
	var i := idx(p)
	if i < 0:
		return 0.0
	var k := cell[i]
	return cell_up[i] / 10.0 if k == WALK or k == CLIMB else 0.0


## Slows a man: clambering over wagons.
func speed_at(p: Vector2) -> float:
	var i := idx(p)
	if i >= 0 and cell[i] == CLIMB:
		return float(rings[cell_ring[i]]["p"].get("climb", 1.0))
	return 1.0


## Inside how many rings.
func depth(p: Vector2) -> int:
	var i := idx(p)
	if i < 0:
		return 0
	return cell_depth[i]


## A man moves from a to b: where he ends up (sliding along what blocks him).
func move(a: Vector2, b: Vector2) -> Vector2:
	if not blocked(b):
		return b
	var bx := Vector2(b.x, a.y)
	if not blocked(bx):
		return bx
	var by := Vector2(a.x, b.y)
	if not blocked(by):
		return by
	return a


## Whether something standing between a and b (heights above the ground at each end, za and zb,
## with the ground under each at ga and gb) cuts the line: walls and buildings taller than it.
func cuts_line(a: Vector2, za: float, b: Vector2, zb: float) -> bool:
	var ia := idx(a)
	var ib := idx(b)
	if ia < 0 and ib < 0 and not _crosses_box(a, b):
		return false
	var d := a.distance_to(b)
	var n := int(d)
	for k in range(1, n):
		var t := float(k) / d
		var p := a.lerp(b, t)
		var i := idx(p)
		if i < 0:
			continue
		var k2 := cell[i]
		if k2 == FREE or k2 == WATER:
			continue
		var z := lerpf(za, zb, t)
		# a man standing on this very spot doesn't hide himself
		if (k2 == WALK or k2 == CLIMB) and (p.distance_to(a) < 1.5 or p.distance_to(b) < 1.5):
			continue
		if z < cell_top[i] / 10.0:
			return true
	return false


func _crosses_box(a: Vector2, b: Vector2) -> bool:
	var box := Rect2(origin, Vector2(gw, gh))
	return box.has_point(a) or box.has_point(b) or Geometry2D.segment_intersects_segment(a, b, box.position, box.position + Vector2(box.size.x, 0)) != null \
		or Geometry2D.segment_intersects_segment(a, b, box.position, box.position + Vector2(0, box.size.y)) != null \
		or Geometry2D.segment_intersects_segment(a, b, box.end, box.end - Vector2(box.size.x, 0)) != null \
		or Geometry2D.segment_intersects_segment(a, b, box.end, box.end - Vector2(0, box.size.y)) != null


## Does what stands at p stop an arrow at z metres above the ground there?
func stops_arrow(p: Vector2, z: float) -> bool:
	var i := idx(p)
	if i < 0:
		return false
	var k := cell[i]
	if k == FREE or k == WATER or k == WALK:
		return false
	return z < cell_top[i] / 10.0


## Share of arrows the parapet stops for a man up on a ring.
func cover_at(p: Vector2) -> float:
	var i := idx(p)
	if i < 0 or (cell[i] != WALK and cell[i] != CLIMB):
		return 0.0
	return float(rings[cell_ring[i]]["p"].get("cover", 0.0))


## Where a man heading for `want` goes now, through the defences: by an open gate, a gap, a
## ladder; failing those (attackers), to work at them. Sets m.work for the work he does there.
func route(sim: RTSim, m: RTSoldier, want: Vector2) -> Vector2:
	m.work = ""
	if m.climbing > 0.0:
		return m.pos
	var dm := depth(m.pos)
	var dw := depth(want)
	if dm == dw:
		return want
	if dw < dm and m.side == 1:
		return m.pos # the defenders keep inside their walls
	var going_in := dw > dm
	var ri := dm if going_in else dm - 1
	if ri < 0 or ri >= rings.size():
		return want
	var r: Dictionary = rings[ri]
	if r["p"].get("climb", 0.0) > 0.0:
		return want # over the wagons, slowly
	# the open ways through this ring
	var best := {}
	var bd := INF
	for list in [gaps, ladders]:
		for c in list:
			if int(c["ring"]) != ri:
				continue
			var a: Vector2 = c["out"] if going_in else c["in"]
			var b: Vector2 = c["in"] if going_in else c["out"]
			var d := m.pos.distance_to(a) + b.distance_to(want)
			if list == ladders:
				d += 15.0 # a ladder is slow: a gap or gate nearly as near is better
			if d < bd:
				bd = d
				best = c
	# an attacker with ladders to spare raises his own rather than go far round to another's
	var own_spot := Vector2.INF
	if m.side == 0 and going_in and ladders_left > 0 and bool(r["p"].get("ladders", false)):
		var on0 := nearest_on(ri, m.pos)
		own_spot = (on0[0] as Vector2) + (on0[1] as Vector2) * (float(r["thick"]) * 0.5 + 1.2)
	var far_round := not best.is_empty() and own_spot != Vector2.INF and m.pos.distance_to(best["out"] if going_in else best["in"]) > m.pos.distance_to(own_spot) + 12.0
	if not best.is_empty() and not far_round and (bd < 400.0 or m.side == 1 or ladders_left <= 0):
		var a2: Vector2 = best["out"] if going_in else best["in"]
		var b2: Vector2 = best["in"] if going_in else best["out"]
		if m.pos.distance_to(a2) < 2.0:
			if best in ladders:
				var climb := float(rules["works"]["ladder"].get("climb_seconds", 4.0))
				if float(best["busy"]) <= sim.time:
					best["busy"] = sim.time + climb
					m.climbing = climb
					m.ladder_to = b2
				return m.pos
			return b2
		return a2
	if m.side != 0 or not going_in:
		return want
	# no way in yet: work at the defences
	if not water.is_empty() and ri == 0:
		# behind water: only the causeway leads there, to the gate (and the wall beside it)
		var wg := _nearest_gate(ri, m.pos)
		if wg < 0:
			return want
		var gt: Dictionary = gates[wg]
		var gn: Vector2 = gt["n"]
		if bool(r["p"].get("ladders", false)) and ladders_left > 0:
			var beside: Vector2 = (gt["pos"] as Vector2) + Vector2(-gn.y, gn.x) * 3.0
			var bspot := beside + gn * (float(r["thick"]) * 0.5 + 1.2)
			if m.pos.distance_to(bspot) < 2.5:
				_raise(ri, beside, gn)
			return bspot
		if m.pos.distance_to(gt["out"]) < 4.0:
			m.work = "gate:%d" % wg
			return m.pos
		return gt["out"]
	var on := nearest_on(ri, m.pos)
	var wall_at: Vector2 = on[0]
	var n: Vector2 = on[1]
	var half := float(r["thick"]) * 0.5
	var spot := wall_at + n * (half + 1.2)
	var gate_i := _nearest_gate(ri, m.pos)
	# with a ram, those near a gate put their shoulders to it
	if ram and gate_i >= 0 and m.pos.distance_to(gates[gate_i]["out"]) < RAM_REACH:
		var rg: Dictionary = gates[gate_i]
		if m.pos.distance_to(rg["out"]) < 4.0:
			m.work = "gate:%d" % gate_i
			return m.pos
		return rg["out"]
	if bool(r["p"].get("ladders", false)) and ladders_left > 0:
		if m.pos.distance_to(spot) < 2.5:
			_raise(ri, wall_at, n)
		return spot
	if gate_i >= 0 and (ram or float(r["p"].get("cut", 0.0)) <= 0.0):
		var g: Dictionary = gates[gate_i]
		if m.pos.distance_to(g["out"]) < 4.0:
			m.work = "gate:%d" % gate_i
			return m.pos
		return g["out"]
	if float(r["p"].get("cut", 0.0)) > 0.0:
		if m.pos.distance_to(spot) < 2.5:
			m.work = "cut:%d:%s" % [ri, _bin_key(ri, wall_at)]
			return m.pos
		return spot
	if gate_i >= 0:
		var g2: Dictionary = gates[gate_i]
		if m.pos.distance_to(g2["out"]) < 4.0:
			m.work = "gate:%d" % gate_i
			return m.pos
		return g2["out"]
	return want


func _nearest_gate(ri: int, p: Vector2) -> int:
	var best := -1
	var bd := INF
	for i in gates.size():
		var g: Dictionary = gates[i]
		if int(g["ring"]) != ri or g["open"]:
			continue
		var d := p.distance_to(g["out"])
		if d < bd:
			bd = d
			best = i
	return best


## A ladder against ring ri at a point of its line (unless one stands within 8 m).
func _raise(ri: int, at: Vector2, n: Vector2) -> void:
	for l in ladders:
		if int(l["ring"]) == ri and (l["pos"] as Vector2).distance_to(at) < 8.0:
			return
	if ladders_left <= 0:
		return
	ladders_left -= 1
	var r: Dictionary = rings[ri]
	var half := float(r["thick"]) * 0.5
	var inner := at - n * (half + (1.2 if float(r["walk_h"]) > 0.0 else 2.0))
	ladders.append({"ring": ri, "pos": at, "out": at + n * (half + 1.2), "in": inner, "busy": 0.0})


func _bin_key(ri: int, at: Vector2) -> String:
	return "%d_%d" % [int(at.x / 3.0), int(at.y / 3.0)]


## A second of the siege: the work at gates and gaps (from the men's m.work), and the men
## climbing ladders.
func step(sim: RTSim, dt: float) -> void:
	var at_gate := {}
	var at_cut := {}
	for m in sim._alive[0]:
		if m.work == "":
			continue
		var parts: PackedStringArray = m.work.split(":")
		if parts[0] == "gate":
			at_gate[int(parts[1])] = int(at_gate.get(int(parts[1]), 0)) + 1
		elif parts[0] == "cut":
			var key := "%s:%s" % [parts[1], parts[2]]
			at_cut[key] = [int(parts[1]), m.pos]
			cuts[key] = float(cuts.get(key, 0.0)) + dt
	var g: Dictionary = rules["gate"]
	for gi in at_gate:
		var gate: Dictionary = gates[gi]
		if gate["open"]:
			continue
		var n := int(at_gate[gi])
		var dmg := float(g["ram_per_second"]) if ram and n >= int(g["ram_crew"]) else float(g["hack_per_man"]) * n
		gate["hp"] = float(gate["hp"]) - dmg * dt
		if float(gate["hp"]) <= 0.0:
			_open_gate(sim, gi)
	for key in at_cut:
		var ri: int = at_cut[key][0]
		var need := float(rings[ri]["p"]["cut"]) * 3.0 # a gap three metres wide
		if float(cuts[key]) >= need:
			cuts.erase(key)
			_open_gap(sim, ri, at_cut[key][1])
	# men on ladders
	for m in sim._alive[0]:
		if m.climbing > 0.0:
			m.climbing -= dt
			if m.climbing <= 0.0:
				m.climbing = 0.0
				m.pos = m.ladder_to


func _open_gate(sim: RTSim, gi: int) -> void:
	var gate: Dictionary = gates[gi]
	gate["open"] = true
	for i in cell_gate.keys():
		if int(cell_gate[i]) == gi:
			cell[i] = FREE
			cell_top[i] = 0
			cell_gate.erase(i)
	gaps.append({"ring": gate["ring"], "pos": gate["pos"], "out": gate["out"], "in": gate["in"]})
	sim.events.append({"kind": "gate", "pos": gate["pos"]})
	sim.log.append("The gate gives way.")


## Three metres of a hedge or palisade cut down near p.
func _open_gap(sim: RTSim, ri: int, p: Vector2) -> void:
	var on := nearest_on(ri, p)
	var at: Vector2 = on[0]
	var n: Vector2 = on[1]
	var half := float(rings[ri]["thick"]) * 0.5
	for y in range(-int(half) - 2, int(half) + 3):
		for x in range(-2, 3):
			var c := at + n * float(y) + Vector2(-n.y, n.x) * float(x)
			var i := idx(c)
			if i >= 0 and cell[i] == WALL and int(cell_ring[i]) == ri:
				cell[i] = FREE
				cell_top[i] = 0
	gaps.append({"ring": ri, "pos": at, "out": at + n * (half + 2.0), "in": at - n * (half + 3.0)})
	sim.events.append({"kind": "gap", "pos": at})
	sim.log.append("A way is cut through the %s." % String(rings[ri]["piece"]).replace("_", " "))


## Places on ring ri's walk (or just behind it) for n men, facing `toward`: the stretch of the
## ring nearest it, spaced `spacing` apart, then further round.
func wall_places(ri: int, n: int, toward: Vector2, spacing: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if ri >= rings.size() or n <= 0:
		return out
	var r: Dictionary = rings[ri]
	var pts: PackedVector2Array = r["pts"]
	var half := float(r["thick"]) * 0.5
	var back := half + (1.2 if float(r["walk_h"]) > 0.0 else 2.5)
	# walk the ring's line from the point nearest `toward`, both ways
	var segs := pts.size() - (1 if line else 0)
	var start := 0
	var bd := INF
	for i in segs:
		var d := pts[i].distance_to(toward)
		if d < bd:
			bd = d
			start = i
	var lengths := []
	var total := 0.0
	for i in segs:
		var l := pts[i].distance_to(pts[(i + 1) % pts.size()])
		lengths.append(l)
		total += l
	var cands: Array[Vector2] = []
	var count := mini(n, int(total / spacing))
	for k in count:
		# alternately right and left of the start
		var off := (k + 1) / 2 * spacing * (1.0 if k % 2 == 0 else -1.0)
		var s := off
		var i := start
		if line:
			var p := Vector2(line_x, clampf(toward.y + off, 5.0, pts[1].y - 5.0))
			cands.append(p + Vector2(back, 0))
			continue
		# along the polyline from pts[start]
		while s > 0.0:
			if s <= float(lengths[i]):
				break
			s -= float(lengths[i])
			i = (i + 1) % segs
		while s < 0.0:
			i = (i - 1 + segs) % segs
			s += float(lengths[i])
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var p2 := a.lerp(b, clampf(s / maxf(0.01, float(lengths[i])), 0.0, 1.0))
		var on := nearest_on(ri, p2)
		var q: Vector2 = (on[0] as Vector2) - (on[1] as Vector2) * back
		cands.append(q)
	for p3 in cands:
		if not blocked(p3):
			out.append(p3)
	while out.size() < n:
		out.append(centre)
	return out

class_name SiegeScene
extends RefCounted
## A besieged settlement in 3D (FieldScene adds it when the field has one): its walls,
## palisades, hedges and wagons, gates, towers, the water ring, and its buildings, made here
## from boxes, cylinders and roofs (no outside models), all in one mesh coloured per vertex.

const COLOURS := {
	"palisade": Color(0.45, 0.33, 0.2), "stockade": Color(0.4, 0.3, 0.19), "stone_wall": Color(0.47, 0.45, 0.41),
	"brick_wall": Color(0.7, 0.55, 0.4), "mud_wall": Color(0.66, 0.53, 0.36), "compound_wall": Color(0.72, 0.62, 0.46),
	"hedge": Color(0.22, 0.32, 0.14), "wagons": Color(0.5, 0.38, 0.24), "gate": Color(0.3, 0.2, 0.12),
	"tower": Color(0.42, 0.38, 0.32), "water": Color(0.22, 0.34, 0.42, 0.9)}
const MERLON := 0.9 # metres: a merlon, then a gap as wide
const WALLS := {"thatch": Color(0.62, 0.52, 0.38), "tile": Color(0.85, 0.82, 0.74), "flat": Color(0.72, 0.6, 0.44),
	"hide": Color(0.68, 0.6, 0.48), "felt": Color(0.86, 0.82, 0.72)}
const ROOFS := {"thatch": Color(0.6, 0.5, 0.28), "tile": Color(0.62, 0.3, 0.2), "flat": Color(0.68, 0.56, 0.4),
	"hide": Color(0.55, 0.45, 0.32), "felt": Color(0.9, 0.86, 0.78)}

var s: SiegeField
var ground: BattleTerrain
var exag := 1.0
var st := SurfaceTool.new()


static func add(parent: Node3D, p_ground: BattleTerrain, p_exag := 1.0) -> void:
	var b := SiegeScene.new()
	b.s = p_ground.siege
	b.ground = p_ground
	b.exag = p_exag
	b._build(parent)


func _y(p: Vector2) -> float:
	return ground.height_at(p) * exag


func _build(parent: Node3D) -> void:
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for ri in s.rings.size():
		_ring(ri)
	for g in s.gates:
		# the gate's posts (towers either side, in stone)
		var r: Dictionary = s.rings[int(g["ring"])]
		var n: Vector2 = g["n"]
		var along := Vector2(-n.y, n.x)
		var stone: bool = r["piece"] in ["stone_wall", "brick_wall", "mud_wall"]
		var post := 4.0 if stone else 1.0
		for side in [-1.0, 1.0]:
			var c: Vector2 = (g["pos"] as Vector2) + along * side * (float(g["width"]) * 0.5 + post * 0.5)
			var y0 := _y(c) - 1.0
			_rect(c, Vector2(post, float(r["thick"]) + (2.0 if stone else 0.6)), along.angle(), y0, y0 + 1.0 + float(r["height"]) + (2.5 if stone else 1.0), COLOURS.get(r["piece"], Color.GRAY).darkened(0.1))
	for t in s.towers:
		var c: Vector2 = t["pos"]
		var n: Vector2 = t["n"]
		var y0 := _y(c) - 0.5
		_rect(c, Vector2(t["size"], t["size"]), n.angle(), y0, y0 + float(t["up"]) + 1.5, COLOURS["tower"])
		_pyramid(c, Vector2(t["size"], t["size"]) * 1.1, n.angle(), y0 + float(t["up"]) + 1.5, y0 + float(t["up"]) + 3.5, ROOFS["thatch"] if s.rings[0]["piece"] in ["palisade", "stockade"] else ROOFS["tile"])
	for bd in s.buildings:
		_building(bd)
	for st in s.stairs:
		_stair(st)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.9
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	parent.add_child(mi)
	if not s.water.is_empty():
		_water(parent)


## A ring of defences: sections along its line, gates where it has them.
func _ring(ri: int) -> void:
	var r: Dictionary = s.rings[ri]
	var pts: PackedVector2Array = r["pts"]
	var piece: String = r["piece"]
	var col: Color = COLOURS.get(piece, Color(0.5, 0.5, 0.5))
	var h := float(r["height"])
	var thick := float(r["thick"])
	var segs := pts.size() - (1 if s.line else 0)
	var step := 4.0 if piece == "wagons" else 2.0
	var walk_h := float(r["walk_h"])
	var acc := 0.0 # metres along the ring so far: the merlons keep one rhythm all the way round
	var step_len := 0.0
	for i in segs:
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var n := int(ceil(a.distance_to(b) / step))
		for k in n:
			var p0 := a.lerp(b, float(k) / n)
			var p1 := a.lerp(b, float(k + 1) / n)
			var mid := (p0 + p1) * 0.5
			if k > 0 or i > 0:
				acc += step_len
			step_len = p0.distance_to(p1)
			var gate := _gate_at(ri, mid)
			var y0 := minf(_y(p0), _y(p1)) - 1.0
			if not gate.is_empty():
				if not gate["open"]:
					_seg(p0, p1, thick * 1.1, y0, y0 + 1.0 + h * 0.85, COLOURS["gate"])
				continue
			match piece:
				"wagons":
					# a wagon, then a gap a man can squeeze through
					_seg(p0, p0.lerp(p1, 0.8), thick * 0.7, y0 + 1.5, y0 + 1.0 + h, col)
				"hedge":
					var j := 0.85 + 0.3 * absf(sin(mid.x * 0.7 + mid.y * 1.3))
					_seg(p0, p1, thick, y0, y0 + 1.0 + h * j, col.darkened(0.1 * j))
				_:
					if piece in ["stone_wall", "brick_wall", "mud_wall"] and walk_h > 0.0:
						# the body up to the walk; a parapet on the outer edge; merlons on it, evenly
						var out := Vector2.LEFT if s.line else (mid - s.centre).normalized()
						var o := out * (thick * 0.5 - 0.3)
						_seg(p0, p1, thick, y0, y0 + 1.0 + walk_h, col)
						_seg(p0 + o, p1 + o, 0.6, y0 + 1.0 + walk_h, y0 + 1.0 + h, col.darkened(0.04))
						var l := p0.distance_to(p1)
						var t0 := 0.0
						while t0 < l - 0.001:
							var into := fposmod(acc + t0, MERLON * 2.0)
							var t1 := minf(l, t0 + maxf(0.02, MERLON * 2.0 - into if into >= MERLON else MERLON - into))
							if into < MERLON:
								_seg(p0.lerp(p1, t0 / l) + o, p0.lerp(p1, t1 / l) + o, 0.6, y0 + 1.0 + h, y0 + 1.75 + h, col.darkened(0.08))
							t0 = t1
					else:
						_seg(p0, p1, thick, y0, y0 + 1.0 + h, col)
						if piece in ["palisade", "stockade"]:
							_seg(p0, p1, thick * 0.4, y0 + 1.0 + h, y0 + 1.4 + h, col.darkened(0.15)) # the points


func _gate_at(ri: int, p: Vector2) -> Dictionary:
	for g in s.gates:
		if int(g["ring"]) == ri and (g["pos"] as Vector2).distance_to(p) <= float(g["width"]) * 0.5 + 0.6:
			return g
	return {}


func _building(bd: Dictionary) -> void:
	var c: Vector2 = bd["pos"]
	var size: Vector2 = bd["size"]
	var ang := float(bd["angle"])
	var roof: String = bd["roof"]
	var wc: Color = WALLS.get(roof, WALLS["thatch"])
	var rc: Color = ROOFS.get(roof, ROOFS["thatch"])
	var j := 0.9 + 0.2 * fposmod(c.x * 0.37 + c.y * 0.11, 1.0) # no two quite alike
	wc = wc * j
	rc = rc * (1.9 - j)
	wc.a = 1.0
	rc.a = 1.0
	var y0 := _y(c) - 0.4
	var wall := float(bd["wall"]) * (1.2 if bd["hall"] else 1.0)
	var top := y0 + 0.4 + wall
	var low := minf(size.x, size.y)
	match bd["shape"]:
		"round":
			_cylinder(c, size.x * 0.5, y0, top, wc, 10)
			_cone(c, size.x * 0.56, top, top + size.x * 0.35, rc, 10)
		"long":
			_rect(c, size, ang, y0, top, wc)
			_gable(c, size * Vector2(1.04, 1.15), ang, top, top + low * 0.45, rc)
		_:
			_rect(c, size, ang, y0, top, wc)
			if roof == "flat":
				_rect(c, size * 1.02, ang, top, top + 0.25, rc)
			elif roof == "tile":
				_pyramid(c, size * 1.08, ang, top, top + low * 0.28, rc)
			else:
				_gable(c, size * 1.1, ang, top, top + low * 0.4, rc)


# --- shapes ----------------------------------------------------------------------

func _tri(a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	st.set_color(col)
	st.add_vertex(a)
	st.set_color(col)
	st.add_vertex(b)
	st.set_color(col)
	st.add_vertex(c)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	_tri(a, b, c, col)
	_tri(a, c, d, col)


## A box between corners given as four ground points (counter-clockwise from above), y0 to y1.
func _prism4(q: Array, y0: float, y1: float, col: Color) -> void:
	var lo: Array[Vector3] = []
	var hi: Array[Vector3] = []
	for p: Vector2 in q:
		lo.append(Vector3(p.x, y0, p.y))
		hi.append(Vector3(p.x, y1, p.y))
	for i in 4:
		var j := (i + 1) % 4
		_quad(lo[i], lo[j], hi[j], hi[i], col)
	_quad(hi[0], hi[1], hi[2], hi[3], col.lightened(0.05))


## A section of wall from a to b, `thick` across.
func _seg(a: Vector2, b: Vector2, thick: float, y0: float, y1: float, col: Color) -> void:
	var t := (b - a).normalized()
	var n := Vector2(-t.y, t.x) * thick * 0.5
	_prism4([a - n, b - n, b + n, a + n], y0, y1, col)


func _rect(c: Vector2, size: Vector2, ang: float, y0: float, y1: float, col: Color) -> void:
	var u := Vector2.from_angle(ang) * size.x * 0.5
	var v := Vector2.from_angle(ang + PI * 0.5) * size.y * 0.5
	_prism4([c - u - v, c + u - v, c + u + v, c - u + v], y0, y1, col)


func _pyramid(c: Vector2, size: Vector2, ang: float, y0: float, y1: float, col: Color) -> void:
	var u := Vector2.from_angle(ang) * size.x * 0.5
	var v := Vector2.from_angle(ang + PI * 0.5) * size.y * 0.5
	var q := [c - u - v, c + u - v, c + u + v, c - u + v]
	var top := Vector3(c.x, y1, c.y)
	for i in 4:
		var a: Vector2 = q[i]
		var b: Vector2 = q[(i + 1) % 4]
		_tri(Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), top, col.darkened(0.06 * (i % 2)))


## A ridged roof along the building's length.
func _gable(c: Vector2, size: Vector2, ang: float, y0: float, y1: float, col: Color) -> void:
	var u := Vector2.from_angle(ang) * size.x * 0.5
	var v := Vector2.from_angle(ang + PI * 0.5) * size.y * 0.5
	var r0 := Vector3((c - u).x, y1, (c - u).y)
	var r1 := Vector3((c + u).x, y1, (c + u).y)
	var a := c - u - v
	var b := c + u - v
	var d := c + u + v
	var e := c - u + v
	_quad(Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), r1, r0, col)
	_quad(Vector3(d.x, y0, d.y), Vector3(e.x, y0, e.y), r0, r1, col.darkened(0.08))
	_tri(Vector3(e.x, y0, e.y), Vector3(a.x, y0, a.y), r0, col.darkened(0.15))
	_tri(Vector3(b.x, y0, b.y), Vector3(d.x, y0, d.y), r1, col.darkened(0.15))


func _cylinder(c: Vector2, rad: float, y0: float, y1: float, col: Color, sides := 12) -> void:
	for i in sides:
		var a := c + Vector2.from_angle(TAU * i / sides) * rad
		var b := c + Vector2.from_angle(TAU * (i + 1) / sides) * rad
		_quad(Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y), col)


func _cone(c: Vector2, rad: float, y0: float, y1: float, col: Color, sides := 12) -> void:
	var top := Vector3(c.x, y1, c.y)
	for i in sides:
		var a := c + Vector2.from_angle(TAU * i / sides) * rad
		var b := c + Vector2.from_angle(TAU * (i + 1) / sides) * rad
		_tri(Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), top, col)


## A stair (a ramp of the wall's stone) or a ladder (two rails and rungs) from the walk down.
func _stair(st: Dictionary) -> void:
	var r: Dictionary = s.rings[int(st["ring"])]
	var top: Vector2 = st["top"]
	var foot: Vector2 = st["foot"]
	var gy := _y(foot)
	var walk := float(r["walk_h"])
	var dir := (foot - top).normalized()
	var side := dir.orthogonal()
	if st["kind"] == "stair":
		var col: Color = COLOURS.get(r["piece"], Color.GRAY).darkened(0.1)
		var start := top + dir * (float(r["thick"]) * 0.0 + 1.3)
		var hi := gy + 0.0 + walk
		var a := start - side
		var b := start + side
		var c := foot + side
		var d := foot - side
		var A := Vector3(a.x, hi, a.y)
		var B := Vector3(b.x, hi, b.y)
		var C := Vector3(c.x, gy, c.y)
		var D := Vector3(d.x, gy, d.y)
		var Ab := Vector3(a.x, gy - 0.5, a.y)
		var Bb := Vector3(b.x, gy - 0.5, b.y)
		_quad(A, B, C, D, col.lightened(0.05)) # the steps' slope
		_tri(A, D, Ab, col)
		_tri(B, Bb, C, col)
		_quad(A, Ab, Bb, B, col)
	else:
		var col2 := Color(0.42, 0.3, 0.17)
		var lean := top + dir * 0.6
		for sd in [-0.35, 0.35]:
			_beam(Vector3(foot.x + side.x * sd, gy, foot.y + side.y * sd), Vector3(lean.x + side.x * sd, gy + walk + 0.8, lean.y + side.y * sd), 0.12, col2)
		for k in int(walk / 0.4):
			var t := (k + 1) * 0.4 / (walk + 0.8)
			var p := foot.lerp(lean, t)
			_beam(Vector3(p.x - side.x * 0.35, gy + t * (walk + 0.8), p.y - side.y * 0.35), Vector3(p.x + side.x * 0.35, gy + t * (walk + 0.8), p.y + side.y * 0.35), 0.07, col2)


## A thin square beam from a to b.
func _beam(a: Vector3, b: Vector3, w: float, col: Color) -> void:
	var d := (b - a).normalized()
	var u := d.cross(Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT).normalized() * w * 0.5
	var v := d.cross(u).normalized() * w * 0.5
	var c := [u + v, -u + v, -u - v, u - v]
	for i in 4:
		var j := (i + 1) % 4
		_quad(a + c[i], a + c[j], b + c[j], b + c[i], col)


## The water ring: a flat band at the water's level.
func _water(parent: Node3D) -> void:
	var w := SurfaceTool.new()
	w.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r: Dictionary = s.rings[0]
	var pts: PackedVector2Array = r["pts"]
	var c := s.centre
	var lvl := _y(c) - 1.6
	var inner := float(s.water[1]) - 1.0
	var outer := float(s.water[1]) + float(s.water[2]) + 1.0
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var da := (a - c).normalized()
		var db := (b - c).normalized()
		var q := [a + da * inner, b + db * inner, b + db * outer, a + da * outer]
		# the causeway out from each gate stays dry
		var dry := false
		for g in s.gates:
			if int(g["ring"]) == 0 and (g["pos"] as Vector2).distance_to((a + b) * 0.5) < 6.0:
				dry = true
		if dry:
			continue
		for k in [0, 2, 1, 0, 3, 2]:
			w.set_normal(Vector3.UP)
			w.add_vertex(Vector3(q[k].x, lvl, q[k].y))
	var mi := MeshInstance3D.new()
	mi.mesh = w.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = COLOURS["water"]
	mat.roughness = 0.15
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)

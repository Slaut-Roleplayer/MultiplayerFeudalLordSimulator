class_name ChargeLibrary
extends RefCounted
## Charges: the symbols placed on a shield.
##
## Built-in charges are vector shapes in unit space: each fits a 1 x 1 box
## centred on (0, 0), y pointing down. They stay sharp at any size.
##
## More charges can be added without code: drop a white silhouette SVG into
## res://assets/charges/ (CC0 or our own art only). Its file name becomes its id.

const SVG_DIR := "res://assets/charges/"

const BUILTIN := [
	"mullet", "sun", "roundel", "annulet", "lozenge", "mascle", "crescent", "cross_patee",
	"billet", "heart", "tower", "crown", "key", "sword", "bell", "wheel", "tree", "fleur_de_lis",
]

## [singular, plural] where English needs help.
const NAMES := {
	"cross_patee": ["cross patée", "crosses patée"],
	"fleur_de_lis": ["fleur-de-lis", "fleurs-de-lis"],
	"sun": ["sun in splendour", "suns in splendour"],
}

static var _shapes := {}
static var _svg := {}
static var _scanned := false


static func ids() -> Array:
	_scan_svg()
	var out: Array = BUILTIN.duplicate()
	for id in _svg:
		if id not in out:
			out.append(id)
	return out


static func display_name(id: String, plural := false) -> String:
	if NAMES.has(id):
		return NAMES[id][1 if plural else 0]
	var n := id.replace("_", " ")
	return n + "s" if plural else n


## Draws one charge centred on `center`, `size` shield units tall.
static func draw_charge(ci: CanvasItem, id: String, center: Vector2, size: float, color: Color, ink: Color, line: float) -> void:
	_scan_svg()
	if _svg.has(id):
		var tex: Texture2D = _svg[id]
		var ts := tex.get_size()
		var s := size / maxf(ts.x, ts.y)
		ci.draw_texture_rect(tex, Rect2(center - ts * s * 0.5, ts * s), false, color)
		return

	var xf := Transform2D(0.0, Vector2(size, size), 0.0, center)
	for prim in shape(id):
		match prim["t"]:
			"poly":
				var p: PackedVector2Array = xf * (prim["p"] as PackedVector2Array)
				if prim.get("ink", false):
					ci.draw_colored_polygon(p, ink)
				else:
					ci.draw_colored_polygon(p, color)
					_ring(ci, p, ink, line)
			"frame":
				var o: PackedVector2Array = xf * (prim["o"] as PackedVector2Array)
				var i: PackedVector2Array = xf * (prim["i"] as PackedVector2Array)
				var n := o.size()
				for k in n:
					var k2 := (k + 1) % n
					ci.draw_colored_polygon(PackedVector2Array([o[k], o[k2], i[k2], i[k]]), color)
				_ring(ci, o, ink, line)
				_ring(ci, i, ink, line)


static func has_shape(id: String) -> bool:
	_scan_svg()
	return _svg.has(id) or not shape(id).is_empty()


## The primitives for a built-in charge (cached).
## {"t": "poly", "p": points, "ink": bool} or {"t": "frame", "o": outer, "i": inner}.
static func shape(id: String) -> Array:
	if not _shapes.has(id):
		_shapes[id] = _build(id)
	return _shapes[id]


static func _poly(p: PackedVector2Array, ink := false) -> Dictionary:
	return {"t": "poly", "p": p, "ink": ink}


static func _polys(list: Array) -> Array:
	var out := []
	for p in list:
		out.append(_poly(p))
	return out


static func _frame(outer: PackedVector2Array, inner: PackedVector2Array) -> Dictionary:
	return {"t": "frame", "o": outer, "i": inner}


static func _star(points: int, outer: float, inner: float, c := Vector2.ZERO) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in points * 2:
		var r := outer if i % 2 == 0 else inner
		out.append(c + Vector2.from_angle(PI * i / points - PI / 2) * r)
	return out


static func _mirror(right: PackedVector2Array) -> PackedVector2Array:
	# right half listed top to bottom -> full closed outline
	var out := right.duplicate()
	var last := right.size() - 1
	for i in range(last, -1, -1):
		if (i == 0 or i == last) and is_zero_approx(right[i].x):
			continue # a point on the centre line is already in the outline
		out.append(Vector2(-right[i].x, right[i].y))
	return out


static func _build(id: String) -> Array:
	match id:
		"mullet":
			return [_poly(_star(5, 0.52, 0.21, Vector2(0, 0.04)))]
		"sun":
			return [_poly(_star(12, 0.5, 0.3))]
		"roundel":
			return [_poly(Heraldry.circle(Vector2.ZERO, 0.44))]
		"annulet":
			return [_frame(Heraldry.circle(Vector2.ZERO, 0.44, 48), Heraldry.circle(Vector2.ZERO, 0.29, 48))]
		"lozenge":
			return [_poly(PackedVector2Array([Vector2(0, -0.5), Vector2(0.34, 0), Vector2(0, 0.5), Vector2(-0.34, 0)]))]
		"mascle":
			return [_frame(
				PackedVector2Array([Vector2(0, -0.5), Vector2(0.34, 0), Vector2(0, 0.5), Vector2(-0.34, 0)]),
				PackedVector2Array([Vector2(0, -0.29), Vector2(0.18, 0), Vector2(0, 0.29), Vector2(-0.18, 0)]))]
		"crescent":
			var cut := Geometry2D.clip_polygons(Heraldry.circle(Vector2(0, 0.07), 0.43, 56), Heraldry.circle(Vector2(0, -0.12), 0.37, 56))
			return _polys(cut)
		"cross_patee":
			return [_poly(PackedVector2Array([
				Vector2(-0.17, -0.48), Vector2(0.17, -0.48), Vector2(0.07, -0.07),
				Vector2(0.48, -0.17), Vector2(0.48, 0.17), Vector2(0.07, 0.07),
				Vector2(0.17, 0.48), Vector2(-0.17, 0.48), Vector2(-0.07, 0.07),
				Vector2(-0.48, 0.17), Vector2(-0.48, -0.17), Vector2(-0.07, -0.07)]))]
		"billet":
			return [_poly(Heraldry.rect(-0.21, -0.42, 0.21, 0.42))]
		"heart":
			return _polys(Heraldry.union_all([
				Heraldry.circle(Vector2(-0.2, -0.14), 0.24), Heraldry.circle(Vector2(0.2, -0.14), 0.24),
				PackedVector2Array([Vector2(-0.43, -0.06), Vector2(0.43, -0.06), Vector2(0, 0.46)])]))
		"tower":
			var body := PackedVector2Array([
				Vector2(-0.3, 0.5), Vector2(-0.3, -0.28), Vector2(-0.38, -0.28), Vector2(-0.38, -0.5),
				Vector2(-0.22, -0.5), Vector2(-0.22, -0.38), Vector2(-0.08, -0.38), Vector2(-0.08, -0.5),
				Vector2(0.08, -0.5), Vector2(0.08, -0.38), Vector2(0.22, -0.38), Vector2(0.22, -0.5),
				Vector2(0.38, -0.5), Vector2(0.38, -0.28), Vector2(0.3, -0.28), Vector2(0.3, 0.5)])
			var door := PackedVector2Array([Vector2(-0.11, 0.5), Vector2(-0.11, 0.3)])
			door.append_array(Heraldry.cubic(Vector2(-0.11, 0.3), Vector2(-0.11, 0.16), Vector2(0.11, 0.16), Vector2(0.11, 0.3), 8))
			door.append(Vector2(0.11, 0.5))
			return [_poly(body), _poly(door, true), _poly(Heraldry.rect(-0.045, -0.16, 0.045, 0.02), true)]
		"crown":
			var rim := PackedVector2Array([
				Vector2(-0.42, 0.3), Vector2(-0.42, -0.2), Vector2(-0.2, 0.02), Vector2(0, -0.3),
				Vector2(0.2, 0.02), Vector2(0.42, -0.2), Vector2(0.42, 0.3)])
			var parts := Heraldry.union_all([rim, Heraldry.circle(Vector2(-0.42, -0.24), 0.08, 20),
				Heraldry.circle(Vector2(0, -0.34), 0.08, 20), Heraldry.circle(Vector2(0.42, -0.24), 0.08, 20)])
			var out := _polys(parts)
			out.append(_poly(Heraldry.rect(-0.42, 0.1, 0.42, 0.15), true))
			return out
		"key":
			var stem := Heraldry.union_all([Heraldry.rect(-0.075, -0.1, 0.075, 0.5),
				Heraldry.rect(0.0, 0.22, 0.24, 0.32), Heraldry.rect(0.0, 0.4, 0.24, 0.5)])
			var out := [_frame(Heraldry.circle(Vector2(0, -0.29), 0.21, 36), Heraldry.circle(Vector2(0, -0.29), 0.09, 36))]
			out.append_array(_polys(stem))
			return out
		"sword":
			var blade := PackedVector2Array([Vector2(-0.085, 0.14), Vector2(-0.085, -0.38), Vector2(0, -0.5), Vector2(0.085, -0.38), Vector2(0.085, 0.14)])
			var out := _polys(Heraldry.union_all([blade, Heraldry.rect(-0.27, 0.14, 0.27, 0.23), Heraldry.rect(-0.055, 0.23, 0.055, 0.4)]))
			out.append(_poly(Heraldry.circle(Vector2(0, 0.44), 0.075, 20)))
			return out
		"bell":
			var right := PackedVector2Array([Vector2(0, -0.36)])
			right.append_array(Heraldry.cubic(Vector2(0, -0.36), Vector2(0.18, -0.36), Vector2(0.2, -0.1), Vector2(0.24, 0.12), 10))
			right.append_array(Heraldry.cubic(Vector2(0.24, 0.12), Vector2(0.27, 0.27), Vector2(0.36, 0.3), Vector2(0.42, 0.33), 8))
			right.append(Vector2(0.42, 0.4))
			var out := [_poly(Heraldry.circle(Vector2(0, -0.42), 0.07, 20)), _poly(_mirror(right))]
			out.append(_poly(Heraldry.circle(Vector2(0, 0.45), 0.065, 20)))
			return out
		"wheel":
			var hub := [Heraldry.circle(Vector2.ZERO, 0.12, 24)]
			for k in 6:
				var a := k * PI / 3
				var d := Vector2.from_angle(a)
				var n := Vector2(-d.y, d.x) * 0.035
				hub.append(PackedVector2Array([n, d * 0.38 + n, d * 0.38 - n, -n]))
			var out := [_frame(Heraldry.circle(Vector2.ZERO, 0.47, 48), Heraldry.circle(Vector2.ZERO, 0.36, 48))]
			out.append_array(_polys(Heraldry.union_all(hub)))
			return out
		"tree":
			var trunk := PackedVector2Array([Vector2(-0.06, 0.05), Vector2(0.06, 0.05), Vector2(0.07, 0.36), Vector2(0.22, 0.5), Vector2(-0.22, 0.5), Vector2(-0.07, 0.36)])
			return _polys(Heraldry.union_all([
				Heraldry.circle(Vector2(0, -0.3), 0.19), Heraldry.circle(Vector2(-0.19, -0.2), 0.17),
				Heraldry.circle(Vector2(0.19, -0.2), 0.17), Heraldry.circle(Vector2(-0.29, 0.0), 0.15),
				Heraldry.circle(Vector2(0.29, 0.0), 0.15), Heraldry.circle(Vector2(0, -0.06), 0.22),
				Heraldry.circle(Vector2(-0.13, 0.08), 0.14), Heraldry.circle(Vector2(0.13, 0.08), 0.14), trunk]))
		"fleur_de_lis":
			return _polys(Heraldry.union_all(_fleur()))
	return []


static func _fleur() -> Array:
	# central petal
	var r := PackedVector2Array([Vector2(0, -0.5)])
	r.append_array(Heraldry.cubic(Vector2(0, -0.5), Vector2(0.16, -0.32), Vector2(0.14, -0.06), Vector2(0.06, 0.08), 10))
	var centre := _mirror(r)
	# right side petal, curling outward and down
	var side := PackedVector2Array([Vector2(0.05, 0.06)])
	side.append_array(Heraldry.cubic(Vector2(0.05, 0.06), Vector2(0.12, -0.24), Vector2(0.4, -0.32), Vector2(0.45, -0.1), 10))
	side.append_array(Heraldry.cubic(Vector2(0.45, -0.1), Vector2(0.48, 0.02), Vector2(0.38, 0.08), Vector2(0.31, 0.02), 6))
	side.append_array(Heraldry.cubic(Vector2(0.31, 0.02), Vector2(0.33, -0.1), Vector2(0.2, -0.1), Vector2(0.15, 0.08), 6))
	var left := PackedVector2Array()
	for p in side:
		left.append(Vector2(-p.x, p.y))
	left.reverse()
	var bar := Heraldry.rect(-0.27, 0.06, 0.27, 0.16)
	var foot := PackedVector2Array([Vector2(-0.07, 0.16), Vector2(0.07, 0.16), Vector2(0.05, 0.3), Vector2(0, 0.46), Vector2(-0.05, 0.3)])
	var foot_r := PackedVector2Array([Vector2(0.1, 0.16), Vector2(0.24, 0.16), Vector2(0.3, 0.3), Vector2(0.2, 0.27)])
	var foot_l := PackedVector2Array([Vector2(-0.1, 0.16), Vector2(-0.2, 0.27), Vector2(-0.3, 0.3), Vector2(-0.24, 0.16)])
	return [centre, side, left, bar, foot, foot_r, foot_l]


static func _ring(ci: CanvasItem, p: PackedVector2Array, color: Color, width: float) -> void:
	var q := p.duplicate()
	q.append(p[0])
	ci.draw_polyline(q, color, width, true)


static func _scan_svg() -> void:
	if _scanned:
		return
	_scanned = true
	if not DirAccess.dir_exists_absolute(SVG_DIR):
		return
	for file in ResourceLoader.list_directory(SVG_DIR):
		if file.get_extension().to_lower() != "svg":
			continue
		var tex := load(SVG_DIR + file) as Texture2D
		if tex != null:
			_svg[file.get_basename().to_lower()] = tex

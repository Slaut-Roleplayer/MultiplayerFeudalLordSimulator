class_name Heraldry
extends RefCounted
## Heraldry definitions and drawing.
##
## Everything is drawn in "shield units": the shield fits a W x H box with (0, 0)
## at its top-left corner. Callers scale with draw_set_transform (see ShieldView),
## so the same code draws a 600 px preview and a 24 px map token.

const W := 100.0
const H := 120.0
const FESS_POINT := Vector2(50.0, 54.0) # centre of the field, where lines cross
const BAND := 22.0 # width of fess, pale, bend, cross...
const BORDURE := 9.0

const TINCTURES := ["or", "argent", "gules", "azure", "vert", "sable", "purpure"]
const METALS := ["or", "argent"]
const COLOURS := ["gules", "azure", "vert", "sable", "purpure"]
const CODES := {
	"or": "or", "argent": "ar", "gules": "gu", "azure": "az",
	"vert": "ve", "sable": "sa", "purpure": "pu",
}
const PAINT := {
	"or": Color(0.89, 0.70, 0.17),
	"argent": Color(0.95, 0.94, 0.90),
	"gules": Color(0.76, 0.12, 0.14),
	"azure": Color(0.13, 0.32, 0.65),
	"vert": Color(0.16, 0.49, 0.25),
	"sable": Color(0.13, 0.12, 0.12),
	"purpure": Color(0.46, 0.21, 0.45),
}
const INK := Color(0.08, 0.07, 0.07)

const DIVISIONS := [
	"plain", "per_pale", "per_fess", "per_bend", "per_bend_sinister", "per_chevron",
	"per_saltire", "quarterly", "paly", "barry", "bendy", "chequy", "gyronny",
]
const DIVISION_WORDS := {
	"plain": "Plain", "per_pale": "Per pale", "per_fess": "Per fess", "per_bend": "Per bend",
	"per_bend_sinister": "Per bend sinister", "per_chevron": "Per chevron",
	"per_saltire": "Per saltire", "quarterly": "Quarterly", "paly": "Paly", "barry": "Barry",
	"bendy": "Bendy", "chequy": "Chequy", "gyronny": "Gyronny",
}
## Divisions so busy that charges and most ordinaries would drown in them.
const BUSY_DIVISIONS := ["paly", "barry", "bendy", "chequy", "gyronny"]

const ORDINARIES := [
	"none", "chief", "fess", "pale", "bend", "bend_sinister", "cross", "saltire", "chevron", "bordure",
]
const ORDINARY_WORDS := {
	"none": "none", "chief": "chief", "fess": "fess", "pale": "pale", "bend": "bend",
	"bend_sinister": "bend sinister", "cross": "cross", "saltire": "saltire",
	"chevron": "chevron", "bordure": "bordure",
}
## Ordinaries that three charges can sit around: "a fess between three mullets".
const BETWEEN_ORDINARIES := ["fess", "chevron"]


# --- Tinctures -------------------------------------------------------------

static func is_metal(t: String) -> bool:
	return t in METALS


static func kind_of(t: String) -> String:
	return "metal" if is_metal(t) else "colour"


static func paint(t: String) -> Color:
	return PAINT.get(t, Color.MAGENTA)


static func code_of(t: String) -> String:
	return CODES.get(t, "??")


## Returns the tincture for a two-letter code, or "" if unknown.
static func tincture_from_code(c: String) -> String:
	for t in CODES:
		if CODES[t] == c:
			return t
	return ""


# --- Geometry helpers --------------------------------------------------------

static var _outline := PackedVector2Array()


## The heater shield: flat top, straight sides, curving to a point.
static func shield_outline() -> PackedVector2Array:
	if _outline.is_empty():
		var shoulder := H * 0.42
		var pts := PackedVector2Array([Vector2(0, 0), Vector2(W, 0), Vector2(W, shoulder)])
		pts.append_array(cubic(Vector2(W, shoulder), Vector2(W, H * 0.78), Vector2(W * 0.62, H * 0.93), Vector2(W * 0.5, H), 16))
		pts.append_array(cubic(Vector2(W * 0.5, H), Vector2(W * 0.38, H * 0.93), Vector2(0, H * 0.78), Vector2(0, shoulder), 16))
		_outline = pts
	return _outline


## Points along a cubic Bezier, excluding the start point.
static func cubic(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, steps: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(1, steps + 1):
		out.append(p0.bezier_interpolate(p1, p2, p3, float(i) / steps))
	return out


static func circle(c: Vector2, r: float, n := 40) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		out.append(c + Vector2.from_angle(TAU * i / n - PI / 2) * r)
	return out


static func rect(x0: float, y0: float, x1: float, y1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])


## A thick line along a polyline, as polygons.
static func band(points: PackedVector2Array, width: float) -> Array:
	return Geometry2D.offset_polyline(points, width * 0.5, Geometry2D.JOIN_MITER, Geometry2D.END_BUTT)


static func clip_to(polys: Array, clip: PackedVector2Array) -> Array:
	var out := []
	for p in polys:
		out.append_array(Geometry2D.intersect_polygons(p, clip))
	return out


## Unions overlapping polygons so they draw without inner outlines.
## Holes left between parts are filled: charges are solid silhouettes.
static func union_all(polys: Array) -> Array:
	var out := []
	for p in polys:
		var merged: PackedVector2Array = p
		var keep := []
		for q in out:
			var m := Geometry2D.merge_polygons(merged, q)
			var outer := _single_outer(m)
			if outer.is_empty():
				keep.append(q) # disjoint: keep both
			else:
				merged = outer
		keep.append(merged)
		out = keep
	return out


## If a merge result is one outline (plus holes), returns that outline; else empty.
static func _single_outer(polys: Array) -> PackedVector2Array:
	if polys.is_empty():
		return PackedVector2Array()
	var big: PackedVector2Array = polys[0]
	for p in polys:
		if absf(signed_area(p)) > absf(signed_area(big)):
			big = p
	var big_cw := Geometry2D.is_polygon_clockwise(big)
	for p in polys:
		if p != big and Geometry2D.is_polygon_clockwise(p) == big_cw:
			return PackedVector2Array() # a second outer outline
	return big


static func signed_area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size():
		var j := (i + 1) % p.size()
		a += p[i].x * p[j].y - p[j].x * p[i].y
	return a * 0.5


# --- Shapes of divisions and ordinaries ------------------------------------

## Areas painted in the field's second tincture (before clipping to the shield).
static func division_regions(division: String) -> Array:
	var c := FESS_POINT
	var far := 400.0
	match division:
		"per_pale":
			return [rect(W * 0.5, -10, W + 10, H + 10)]
		"per_fess":
			return [rect(-10, c.y, W + 10, H + 10)]
		"per_bend":
			return [PackedVector2Array([Vector2(-50, -60), Vector2(W + 50, H + 60), Vector2(-50, H + 60)])]
		"per_bend_sinister":
			return [PackedVector2Array([Vector2(W + 50, -60), Vector2(-50, H + 60), Vector2(W + 50, H + 60)])]
		"per_chevron":
			return [PackedVector2Array([Vector2(-10, 111.2), Vector2(50, 44), Vector2(110, 111.2), Vector2(110, 200), Vector2(-10, 200)])]
		"per_saltire":
			return [
				PackedVector2Array([c + (Vector2(0, 0) - c) * 4, c, c + (Vector2(0, 2 * c.y) - c) * 4]),
				PackedVector2Array([c + (Vector2(W, 0) - c) * 4, c, c + (Vector2(W, 2 * c.y) - c) * 4]),
			]
		"quarterly":
			return [rect(W * 0.5, -10, W + 10, c.y), rect(-10, c.y, W * 0.5, H + 10)]
		"paly":
			var out := []
			for i in [1, 3, 5]:
				out.append(rect(i * W / 6, -10, (i + 1) * W / 6, H + 10))
			return out
		"barry":
			var out := []
			for i in [1, 3, 5, 7]:
				out.append(rect(-10, i * H / 8, W + 10, (i + 1) * H / 8))
			return out
		"bendy":
			var out := []
			var dir := Vector2(W, H).normalized()
			var nrm := Vector2(-dir.y, dir.x)
			var step := 15.0
			for i in range(-5, 6, 2):
				var base := Vector2(W / 2, H / 2) + nrm * (i * step)
				out.append_array(band(PackedVector2Array([base - dir * far, base + dir * far]), step))
			return out
		"chequy":
			var out := []
			for i in 6:
				for j in 7:
					if (i + j) % 2 == 1:
						out.append(rect(i * W / 6, j * H / 7, (i + 1) * W / 6, (j + 1) * H / 7))
			return out
		"gyronny":
			var out := []
			for k in [1, 3, 5, 7]:
				out.append(PackedVector2Array([c, c + Vector2.from_angle(k * PI / 4) * far, c + Vector2.from_angle((k + 1) * PI / 4) * far]))
			return out
	return []


## The ordinary's area (before clipping). The bordure is drawn separately.
static func ordinary_regions(ordinary: String) -> Array:
	var c := FESS_POINT
	var b := BAND
	match ordinary:
		"chief":
			return [rect(-10, -10, W + 10, H * 0.27)]
		"fess":
			return [rect(-10, c.y - b / 2, W + 10, c.y + b / 2)]
		"pale":
			return [rect(W / 2 - b / 2, -10, W / 2 + b / 2, H + 10)]
		"bend":
			return band(PackedVector2Array([Vector2(-50, -60), Vector2(W + 50, H + 60)]), b)
		"bend_sinister":
			return band(PackedVector2Array([Vector2(W + 50, -60), Vector2(-50, H + 60)]), b)
		"cross":
			return union_all([rect(W / 2 - b / 2, -10, W / 2 + b / 2, H + 10), rect(-10, c.y - b / 2, W + 10, c.y + b / 2)])
		"saltire":
			var a := band(PackedVector2Array([c + (Vector2(0, 0) - c) * 3, c + (Vector2(W, 2 * c.y) - c) * 3]), b * 0.9)
			var d := band(PackedVector2Array([c + (Vector2(W, 0) - c) * 3, c + (Vector2(0, 2 * c.y) - c) * 3]), b * 0.9)
			return union_all(a + d)
		"chevron":
			return band(PackedVector2Array([Vector2(-10, 111.2), Vector2(50, 44), Vector2(110, 111.2)]), b * 0.85)
	return []


## Where charges go: an array of [centre: Vector2, size: float].
static func charge_slots(arms: CoatOfArms) -> Array:
	var n := clampi(arms.count, 1, 3)
	var table: Array
	match arms.ordinary:
		"chief":
			table = [[[50, 76, 36]], [[31, 70, 24], [69, 70, 24]], [[31, 58, 22], [69, 58, 22], [50, 90, 22]]]
		"fess":
			table = [[[50, 54, 18]], [[30, 54, 16], [70, 54, 16]], [[30, 24, 22], [70, 24, 22], [50, 88, 22]]]
		"chevron":
			table = [[[50, 82, 24]], [[24, 26, 20], [76, 26, 20]], [[24, 26, 20], [76, 26, 20], [50, 88, 22]]]
		_:
			table = [[[50, 56, 58]], [[29, 52, 32], [71, 52, 32]], [[29, 36, 30], [71, 36, 30], [50, 80, 30]]]
	var out := []
	for s in table[n - 1]:
		var p := Vector2(s[0], s[1])
		var sz: float = s[2]
		if arms.ordinary == "bordure":
			p = FESS_POINT + (p - FESS_POINT) * 0.8
			sz *= 0.8
		out.append([p, sz])
	return out


# --- Drawing ---------------------------------------------------------------

## Draws a coat of arms on any CanvasItem, in shield units.
## px_per_unit is the current scale, so lines stay visible on tiny tokens.
static func paint_arms(ci: CanvasItem, arms: CoatOfArms, px_per_unit: float, shading := true) -> void:
	var line := maxf(0.9, 1.1 / px_per_unit)
	var outline := shield_outline()
	var field := outline

	if arms.ordinary == "bordure":
		ci.draw_colored_polygon(outline, paint(arms.t_ord))
		var inner := Geometry2D.offset_polygon(outline, -BORDURE)
		if inner.size() > 0:
			field = inner[0]

	ci.draw_colored_polygon(field, paint(arms.t1))
	if arms.division != "plain":
		for p in clip_to(division_regions(arms.division), field):
			ci.draw_colored_polygon(p, paint(arms.t2))
			_ring(ci, p, INK, line * 0.6)

	if arms.ordinary == "bordure":
		_ring(ci, field, INK, line * 0.6)
	elif arms.ordinary != "none":
		for p in clip_to(ordinary_regions(arms.ordinary), field):
			ci.draw_colored_polygon(p, paint(arms.t_ord))
			_ring(ci, p, INK, line * 0.6)

	if arms.charge != "none":
		for slot in charge_slots(arms):
			ChargeLibrary.draw_charge(ci, arms.charge, slot[0], slot[1], paint(arms.t_charge), INK, line * 0.6)

	if shading:
		_shade(ci, outline)
	_ring(ci, outline, INK, line * 1.6)


## Soft light from the top left, shadow towards the point.
static func _shade(ci: CanvasItem, outline: PackedVector2Array) -> void:
	var light := PackedColorArray()
	var dark := PackedColorArray()
	for p in outline:
		var k := clampf(p.x / W * 0.5 + p.y / H, 0.0, 1.0)
		light.append(Color(1, 1, 1, 0.2 * (1.0 - k)))
		dark.append(Color(0, 0, 0, 0.22 * clampf((p.y / H - 0.35) / 0.65, 0.0, 1.0)))
	ci.draw_polygon(outline, light)
	ci.draw_polygon(outline, dark)


static func _ring(ci: CanvasItem, p: PackedVector2Array, color: Color, width: float) -> void:
	if p.size() < 2:
		return
	var q := p.duplicate()
	q.append(p[0])
	ci.draw_polyline(q, color, width, true)

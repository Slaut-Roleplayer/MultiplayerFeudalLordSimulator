class_name PaintedMap
extends RefCounted
## The CPU twin of hex_common.gdshaderinc's top_patches(): whether the map, as painted, shows
## water at a point. The painted coast wanders off the hex edges, so anything placed on land
## (houses, trees) asks this rather than the hex grid. Floats differ a hair from the GPU's, so
## callers keep a small margin.

const WARP := 0.55
const LAND_GROW := 1.3
const LAND_NOISE := 0.8
const WATER_GROW := 1.1
const WATER_NOISE := 0.5

var world: WorldData
var cols := 0
var rows := 0


func _init(p_world: WorldData) -> void:
	world = p_world
	cols = world.hex.cols
	rows = world.hex.rows


static func fract(x: float) -> float:
	return x - floorf(x)


static func hash2(p: Vector2) -> float:
	var a := fract(p.x * 0.1031)
	var b := fract(p.y * 0.1031)
	var c := fract(p.x * 0.1031)
	var d := a * (b + 33.33) + b * (c + 33.33) + c * (a + 33.33)
	a += d
	b += d
	c += d
	return fract((a + b) * c)


static func vnoise(p: Vector2) -> float:
	var i := p.floor()
	var f := p - i
	f = f * f * (Vector2(3, 3) - 2.0 * f)
	var a := hash2(i)
	var b := hash2(i + Vector2(1, 0))
	var c := hash2(i + Vector2(0, 1))
	var d := hash2(i + Vector2(1, 1))
	return lerpf(lerpf(a, b, f.x), lerpf(c, d, f.x), f.y)


static func hex_at(u: Vector2) -> Vector2i:
	var size := 1.0 / sqrt(3.0)
	var qa := (sqrt(3.0) / 3.0 * u.x - u.y / 3.0) / size
	var ra := (2.0 / 3.0 * u.y) / size
	var cx := qa
	var cy := -qa - ra
	var cz := ra
	var rx := roundf(cx)
	var ry := roundf(cy)
	var rz := roundf(cz)
	var dx := absf(rx - cx)
	var dy := absf(ry - cy)
	var dz := absf(rz - cz)
	if dx > dy and dx > dz:
		rx = -ry - rz
	elif dy > dz:
		ry = -rx - rz
	else:
		rz = -rx - ry
	var row := int(rz)
	return Vector2i(int(rx) + (row - (row & 1)) / 2, row)


func hex_centre(h: Vector2i) -> Vector2:
	return Vector2(h.x + 0.5 * float(h.y & 1), h.y * world.hex.row_h)


static func hex_norm(d: Vector2) -> float:
	var a := absf(d.x)
	var b := absf(d.dot(Vector2(0.5, 0.8660254)))
	var c := absf(d.dot(Vector2(0.5, -0.8660254)))
	return maxf(a, maxf(b, c)) * 2.0


func _water(h: Vector2i) -> bool:
	return world.water[h.y * cols + h.x] > 0


func water_at(wpos: Vector2) -> bool:
	var us := wpos / world.hex.unit
	var u_true := Vector2(us.x / world.hex.squash, us.y)
	var u := u_true + (Vector2(vnoise(u_true * 0.7), vnoise(u_true * 0.7 + Vector2(5.2, 1.3))) - Vector2(0.5, 0.5)) * WARP \
		+ (Vector2(vnoise(u_true * 1.9 + Vector2(3.1, 3.1)), vnoise(u_true * 1.9 + Vector2(7.7, 2.9))) - Vector2(0.5, 0.5)) * WARP * 0.4
	var h0 := hex_at(u)
	var best_p := -10.0
	var best_h := h0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var c := h0 + Vector2i(dx, dy)
			if c.x < 0 or c.y < 0 or c.x >= cols or c.y >= rows:
				continue
			var is_water := _water(c)
			var hh := hash2(Vector2(c) * 0.731 + Vector2(4.17, 4.17))
			var n := hex_norm(u - hex_centre(c))
			var wob := (vnoise(u * 2.3 + Vector2.ONE * hh * 41.0) - 0.5) + 0.5 * (vnoise(u * 6.1 + Vector2.ONE * hh * 13.0) - 0.5) \
				+ 0.12 * (vnoise(u * 17.0 + Vector2.ONE * hh * 7.0) - 0.5)
			var reach := WATER_GROW + WATER_NOISE * wob if is_water else LAND_GROW + LAND_NOISE * wob
			if c == h0:
				reach = maxf(reach, 0.85)
			if n < reach:
				var pr := hh * 0.5 - 1.0 if is_water else hh
				if c == h0:
					pr -= 0.0001
				if pr > best_p:
					best_p = pr
					best_h = c
	var ht := hex_at(u_true)
	if ht.x >= 0 and ht.y >= 0 and ht.x < cols and ht.y < rows and ht != best_h:
		if hex_norm(u_true - hex_centre(ht)) < 0.55 and _water(ht) != _water(best_h):
			best_h = ht
	return _water(best_h)


## Land under the point and all around it within r pixels (a margin for float differences).
func land_around(p: Vector2, r: float) -> bool:
	if water_at(p):
		return false
	for k in 4:
		var a := k * PI / 2.0 + 0.4
		if water_at(p + Vector2(cos(a), sin(a)) * r):
			return false
	return true

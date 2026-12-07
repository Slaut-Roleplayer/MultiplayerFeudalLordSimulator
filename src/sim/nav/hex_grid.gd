class_name HexGrid
extends RefCounted
## The world's hex grid, as in the source world: pointy-top hexes, "odd-r" offset rows,
## id = r * cols + q. Squashed horizontally on the map.
##
## Every hex has a centre point that is NOT its geometric centre: a fixed random offset,
## the same every time, so paths and roads through hex centres don't look like a grid.
## A settlement's hex uses the settlement's own position as its centre.

const OFFSET_X := 0.3 # random offset range, in map units (a hex is 0.6 wide after the squash)
const OFFSET_Y := 0.4 # rows are 0.866 apart

var cols := 0
var rows := 0
var unit := 10.0 # pixels per map unit
var squash := 0.6
var row_h := 0.8660254
var _centres := PackedVector2Array()

const _EVEN := [Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, -1), Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1)]
const _ODD := [Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(1, 1)]


func setup(p_cols: int, p_rows: int, p_unit: float, p_squash: float, p_row_h: float) -> void:
	cols = p_cols
	rows = p_rows
	unit = p_unit
	squash = p_squash
	row_h = p_row_h
	_centres.resize(cols * rows)
	for i in cols * rows:
		var h := hash(i * 2654435761 + 977)
		var ox := (float(h & 0xffff) / 65535.0 - 0.5) * OFFSET_X
		var oy := (float((h >> 16) & 0xffff) / 65535.0 - 0.5) * OFFSET_Y
		_centres[i] = base_centre(i) + Vector2(ox, oy) * unit


func count() -> int:
	return cols * rows


## The geometric centre of a hex, in map pixels.
func base_centre(id: int) -> Vector2:
	var q := id % cols
	var r := id / cols
	return Vector2((q + 0.5 * (r & 1)) * squash, r * row_h) * unit


## The hex's centre point, with its random offset.
func centre(id: int) -> Vector2:
	return _centres[id]


func set_centre(id: int, p: Vector2) -> void:
	_centres[id] = p


## The hex containing a map point, or -1 off the grid.
func id_at(p: Vector2) -> int:
	var x := p.x / unit / squash
	var y := p.y / unit
	var size := 1.0 / sqrt(3.0)
	var qa := (sqrt(3.0) / 3.0 * x - y / 3.0) / size
	var ra := (2.0 / 3.0 * y) / size
	var cx := qa
	var cz := ra
	var cy := -cx - cz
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
	var col := int(rx) + (row - (row & 1)) / 2
	if col < 0 or row < 0 or col >= cols or row >= rows:
		return -1
	return row * cols + col


func neighbours(id: int) -> PackedInt32Array:
	var q := id % cols
	var r := id / cols
	var out := PackedInt32Array()
	for d in (_ODD if r & 1 else _EVEN):
		var nq: int = q + d.x
		var nr: int = r + d.y
		if nq >= 0 and nr >= 0 and nq < cols and nr < rows:
			out.append(nr * cols + nq)
	return out


## Hexes within `radius` steps of a hex (itself included), nearest rings first.
func within(id: int, radius: int) -> PackedInt32Array:
	var out := PackedInt32Array([id])
	var seen := {id: true}
	var ring := PackedInt32Array([id])
	for r in radius:
		var next := PackedInt32Array()
		for h in ring:
			for n in neighbours(h):
				if not seen.has(n):
					seen[n] = true
					next.append(n)
					out.append(n)
		ring = next
	return out


## The six corners of a hex (geometric, not offset), for drawing.
func corners(id: int) -> PackedVector2Array:
	var c := base_centre(id)
	var rad := 1.0 / sqrt(3.0) * unit
	var out := PackedVector2Array()
	for i in 6:
		var a := deg_to_rad(60.0 * i - 30.0)
		out.append(c + Vector2(cos(a) * rad * squash, sin(a) * rad))
	return out

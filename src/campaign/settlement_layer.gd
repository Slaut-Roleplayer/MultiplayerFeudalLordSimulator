class_name SettlementLayer
extends Node2D
## Draws every settlement as a marker in its faction's colour, with names that
## appear as you zoom in. Markers and text keep the same size on screen.

const INK := Color(0.1, 0.09, 0.08)
const PAPER := Color(0.95, 0.92, 0.84)
const NAME_ZOOM := {"town": 0.3, "castle": 0.6, "village": 1.25}

var world: WorldData
var zoom := 1.0:
	set(v):
		zoom = v
		queue_redraw()
var hovered := {}
var selected := {}
var font: Font = ThemeDB.fallback_font


func set_hovered(s: Dictionary) -> void:
	if s != hovered:
		hovered = s
		queue_redraw()


func set_selected(s: Dictionary) -> void:
	selected = s
	queue_redraw()


## The settlement under a map point, within a few screen pixels.
func pick(p: Vector2) -> Dictionary:
	var best := {}
	var best_d := INF
	for s in world.settlements:
		var r: float = {"town": 9.0, "castle": 7.0, "village": 5.0}[s["role"]] / zoom
		var d: float = (s["pos"] as Vector2).distance_to(p)
		if d <= r + 3.0 / zoom and d < best_d:
			best = s
			best_d = d
	return best


func _draw() -> void:
	if world == null:
		return
	var k := 1.0 / zoom
	for s in [selected, hovered]:
		if not s.is_empty():
			_draw_bonds(s, k)
	for role in ["village", "castle", "town"]:
		for s in world.settlements:
			if s["role"] == role:
				_draw_marker(s, k)
	# Names: most important first; a name that would overlap one already placed is skipped.
	var placed: Array[Rect2] = []
	for s in [selected, hovered]:
		if not s.is_empty():
			placed.append(_draw_name(s, k, true, []))
	for s in _by_importance():
		if zoom >= NAME_ZOOM[s["role"]] and s != hovered and s != selected:
			var r := _draw_name(s, k, false, placed)
			if r.has_area():
				placed.append(r)


## Lines between a centre and its villages.
func _draw_bonds(s: Dictionary, k: float) -> void:
	var centre: Dictionary = s
	if s["role"] == "village":
		centre = world.by_id.get(s["bound_to"], {})
	if centre.is_empty():
		return
	for vid in centre["villages"]:
		var v: Dictionary = world.by_id.get(vid, {})
		if not v.is_empty() and not v.get("ruin", false):
			draw_dashed_line(centre["pos"], v["pos"], Color(INK, 0.75), 1.6 * k, 5.0 * k, true)


func _draw_marker(s: Dictionary, k: float) -> void:
	var p: Vector2 = s["pos"]
	if s.get("ruin", false):
		var r := 3.0 * k
		draw_line(p + Vector2(-r, -r), p + Vector2(r, r), Color(INK, 0.7), 1.4 * k)
		draw_line(p + Vector2(-r, r), p + Vector2(r, -r), Color(INK, 0.7), 1.4 * k)
		return
	var col := world.faction_colour(s["faction"])
	var edge := INK if col.get_luminance() > 0.3 else PAPER
	var hot := s == hovered or s == selected
	var grow := 1.25 if hot else 1.0
	match s["role"]:
		"village":
			draw_circle(p, 3.6 * k * grow, edge)
			draw_circle(p, 2.5 * k * grow, col)
		"castle":
			var h := 5.5 * k * grow
			var tower := PackedVector2Array([
				p + Vector2(-h, h), p + Vector2(-h, -h * 0.5), p + Vector2(-h * 0.5, -h * 0.5),
				p + Vector2(-h * 0.5, -h), p + Vector2(h * 0.5, -h), p + Vector2(h * 0.5, -h * 0.5),
				p + Vector2(h, -h * 0.5), p + Vector2(h, h)])
			draw_colored_polygon(tower, col)
			_outline(tower, edge, 1.6 * k)
		"town":
			var r := 7.5 * k * grow
			var walls := PackedVector2Array()
			for i in 8:
				walls.append(p + Vector2.from_angle(TAU * i / 8.0 + PI / 8.0) * r)
			draw_colored_polygon(walls, col)
			_outline(walls, edge, 2.0 * k)
			draw_circle(p, r * 0.32, edge)


var _order: Array[Dictionary] = []


func _by_importance() -> Array[Dictionary]:
	if _order.size() != world.settlements.size(): # villages are founded during the game
		var rank := {"town": 0, "castle": 1, "village": 2}
		_order = world.settlements.duplicate()
		_order.sort_custom(func(a, b):
			if a["role"] != b["role"]:
				return rank[a["role"]] < rank[b["role"]]
			return a["population"] > b["population"])
	return _order


## Draws a name above its marker unless it would overlap `placed`.
## Returns the screen-space-sized rectangle it took (in map units), or an empty one.
func _draw_name(s: Dictionary, k: float, strong: bool, placed: Array) -> Rect2:
	var fs: int = {"town": 15, "castle": 13, "village": 12}[s["role"]] + (1 if strong else 0)
	var text: String = ("Ruins of " + s["name"]) if s.get("ruin", false) else s["name"]
	var sz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var lift: float = {"town": 12.0, "castle": 10.0, "village": 7.0}[s["role"]]
	var p: Vector2 = s["pos"]
	var rect := Rect2(p + Vector2(-sz.x * 0.5, -lift - sz.y * 0.8) * k, sz * k).grow(2.0 * k)
	for r in placed:
		if rect.intersects(r):
			return Rect2()
	draw_set_transform(p, 0.0, Vector2(k, k))
	var at := Vector2(-sz.x * 0.5, -lift)
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(PAPER, 0.9))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, INK)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	return rect


func _outline(p: PackedVector2Array, c: Color, w: float) -> void:
	var q := p.duplicate()
	q.append(p[0])
	draw_polyline(q, c, w, true)

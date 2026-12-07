class_name GroupLayer
extends Node2D
## Draws the simulation's groups (caravans for now) on the campaign map.

const INK := Color(0.1, 0.09, 0.08)
const PAPER := Color(0.95, 0.92, 0.84)

var sim: WorldSim
var zoom := 1.0
var hovered: Group = null
var font: Font = ThemeDB.fallback_font


func pick(p: Vector2) -> Group:
	var best: Group = null
	var best_d := 9.0 / zoom
	for g in sim.groups:
		var d := g.pos.distance_to(p)
		if d < best_d:
			best = g
			best_d = d
	return best


func _draw() -> void:
	if sim == null:
		return
	var k := 1.0 / zoom
	if hovered != null and hovered.target >= 0:
		var pts := PackedVector2Array([hovered.pos])
		pts.append_array(hovered.path)
		for i in pts.size() - 1:
			draw_dashed_line(pts[i], pts[i + 1], Color(INK, 0.6), 1.5 * k, 5.0 * k, true)
	for g in sim.groups:
		_draw_caravan(g, k, g == hovered)
	if hovered != null and zoom >= 0.5:
		_label(hovered, k)


## A pack load: a faction-coloured diamond with a dark strap (castles are towers, towns rings).
func _draw_caravan(g: Group, k: float, hot: bool) -> void:
	var col := sim.world.faction_colour(g.faction)
	var edge := INK if col.get_luminance() > 0.3 else PAPER
	var s := (5.0 if not hot else 6.5) * k
	var p := g.pos
	var body := PackedVector2Array([p + Vector2(0, -s), p + Vector2(s, 0), p + Vector2(0, s), p + Vector2(-s, 0)])
	draw_colored_polygon(body, col)
	var outline := body.duplicate()
	outline.append(body[0])
	draw_polyline(outline, edge, 1.4 * k, true)
	draw_line(p + Vector2(-s * 0.5, -s * 0.5), p + Vector2(s * 0.5, s * 0.5), edge, 1.2 * k, true)
	if not g.landed:
		draw_circle(p + Vector2(0, -s), 1.8 * k, edge) # free traders get a dot


func _label(g: Group, k: float) -> void:
	var text := g.name
	var sz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
	draw_set_transform(g.pos, 0.0, Vector2(k, k))
	var at := Vector2(-sz.x * 0.5, -10)
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(PAPER, 0.9))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, INK)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

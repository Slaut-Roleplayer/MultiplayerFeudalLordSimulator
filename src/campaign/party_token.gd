class_name PartyToken
extends Node2D
## A party on the campaign map: its shield as the token, its route as a dotted line.

signal arrived(target: Dictionary)

## Map units per day on open grassland. The map is about 300 units wide.
const BASE_UNITS_PER_DAY := 20.0
const TOKEN_PX := 34.0 # token height on screen

var world: WorldData
var arms: CoatOfArms
var display_name := "Your warband"
var speed_factor := 1.0 # from the leader's wayfinding
var path := PackedVector2Array()
var modes := PackedByteArray()
var target := {} # settlement we are heading to, if any
var zoom := 1.0:
	set(v):
		zoom = v
		queue_redraw()


func go_to(point: Vector2, settlement := {}) -> bool:
	var r := world.find_route(position, point)
	path = r["points"]
	modes = r["modes"]
	target = settlement
	if path.size() > 0:
		path.remove_at(0) # our own position
	queue_redraw()
	return not path.is_empty() or position.distance_to(point) < 1.0


func is_moving() -> bool:
	return not path.is_empty()


## Moves along the path for `hours` of game time.
func advance(hours: float) -> void:
	if path.is_empty():
		return
	while hours > 0.0 and not path.is_empty():
		var next := path[0]
		var mode: int = modes[0] if not modes.is_empty() else WorldData.MODE_LAND
		var speed := BASE_UNITS_PER_DAY * speed_factor * world.cell_px / 24.0 / world.mode_cost(mode, position) # px per hour
		var dist := position.distance_to(next)
		var step := speed * hours
		if step >= dist:
			position = next
			hours -= dist / speed
			path.remove_at(0)
			if not modes.is_empty():
				modes.remove_at(0)
		else:
			position += (next - position) / dist * step
			hours = 0.0
	queue_redraw()
	if path.is_empty():
		arrived.emit(target)


func _draw() -> void:
	var k := 1.0 / zoom
	if not path.is_empty():
		var pts := PackedVector2Array([Vector2.ZERO])
		for p in path:
			pts.append(p - position)
		for i in pts.size() - 1:
			draw_dashed_line(pts[i], pts[i + 1], Color(0.1, 0.08, 0.06, 0.85), 2.2 * k, 7.0 * k, true)
		var end := pts[pts.size() - 1]
		draw_circle(end, 5.0 * k, Color(0.1, 0.08, 0.06, 0.85))
		draw_circle(end, 3.0 * k, Color(0.95, 0.9, 0.78))
	if arms == null:
		return
	# The shield stands on its point at the party's position.
	var s := TOKEN_PX / Heraldry.H * k
	var off := Vector2(-Heraldry.W * 0.5, -Heraldry.H - 4.0) * s
	draw_circle(Vector2.ZERO, 3.0 * k, Color(0.1, 0.08, 0.06))
	draw_set_transform(off, 0.0, Vector2(s, s))
	Heraldry.paint_arms(self, arms, s * zoom)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

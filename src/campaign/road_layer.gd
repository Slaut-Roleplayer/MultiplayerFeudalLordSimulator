class_name RoadLayer
extends Node2D
## Draws roads and bridges, and optionally the traffic that decides where roads go:
## hours spent by groups in each cell (amber) and fording spots on rivers (blue).

const ROAD := Color(0.42, 0.29, 0.17, 0.9)
const ROAD_EDGE := Color(0.93, 0.88, 0.74, 0.55)
const BRIDGE := Color(0.18, 0.15, 0.12)
const HEAT := Color(0.95, 0.55, 0.1)
const FORD := Color(0.2, 0.45, 0.95)

var sim: WorldSim
var zoom := 1.0:
	set(v):
		zoom = v
		queue_redraw()
var show_traffic := false:
	set(v):
		show_traffic = v
		queue_redraw()
var show_grid := false:
	set(v):
		show_grid = v
		queue_redraw()
var view_rect := Rect2() # visible part of the map, for the grid
var _drawn_roads := -1
var _lines: Array[PackedVector2Array] = []
var _since := 0.0


func _process(delta: float) -> void:
	# redraw when a road season added roads, and now and then while traffic is shown
	_since += delta
	if sim != null and (sim.roads_built != _drawn_roads or (show_traffic and _since > 1.0)):
		if sim.roads_built != _drawn_roads or _lines.is_empty():
			_lines = sim.world.roads.polylines()
		_drawn_roads = sim.roads_built
		_since = 0.0
		queue_redraw()


func _draw() -> void:
	if sim == null:
		return
	var roads := sim.world.roads
	var k := 1.0 / zoom
	var w := clampf(2.0 * k, 0.8, 4.0) # about 2 px on screen, thinner than a hex close up
	if show_traffic:
		_draw_traffic(k)
	if show_grid and zoom >= 0.5:
		_draw_grid(k)
	if _lines.is_empty() and roads.node_count() > 0:
		_lines = roads.polylines()
	for line in _lines:
		draw_polyline(line, ROAD_EDGE, w + 1.6 * k, true)
	for line in _lines:
		draw_polyline(line, ROAD, w, true)
	for e in roads.edges:
		for id in [e.x, e.y]:
			if roads.bridges.has(id):
				var a := roads.node_pos(e.x)
				var b := roads.node_pos(e.y)
				var mid := roads.node_pos(id)
				var dir := (b - a).normalized()
				var side := Vector2(-dir.y, dir.x) * (w * 0.9 + 1.0 * k)
				var half := dir * clampf(5.0 * k, 1.5, 6.0)
				draw_line(mid - half + side, mid + half + side, BRIDGE, 1.2 * k, true)
				draw_line(mid - half - side, mid + half - side, BRIDGE, 1.2 * k, true)


func _draw_traffic(k: float) -> void:
	var world := sim.world
	# scale to the busy hexes (95th percentile), not to the single busiest one
	var vals := PackedFloat32Array()
	for h in sim.heat:
		if h > 0.0:
			vals.append(h)
	if not vals.is_empty():
		vals.sort()
		var top := maxf(0.001, vals[int(vals.size() * 0.95)])
		for i in sim.heat.size():
			var h := sim.heat[i]
			if h > 0.0:
				draw_colored_polygon(world.hex.corners(i), Color(HEAT, clampf(h / top, 0.2, 0.9)))
	var ftop := 0.0
	for c in sim.crossings:
		ftop = maxf(ftop, sim.crossings[c])
	for c in sim.crossings:
		draw_circle(world.hex.centre(c), (2.0 + 5.0 * sqrt(sim.crossings[c] / ftop)) * maxf(1.0, k * 0.6), Color(FORD, 0.8))


## Hex outlines over the visible part of the map, with each hex's offset centre point.
func _draw_grid(k: float) -> void:
	var world := sim.world
	var hx := world.hex
	var r := view_rect.grow(20.0)
	var q0 := maxi(0, int(r.position.x / (hx.squash * hx.unit)) - 1)
	var q1 := mini(hx.cols - 1, int(r.end.x / (hx.squash * hx.unit)) + 1)
	var r0 := maxi(0, int(r.position.y / (hx.row_h * hx.unit)) - 1)
	var r1 := mini(hx.rows - 1, int(r.end.y / (hx.row_h * hx.unit)) + 1)
	var line := Color(0.1, 0.08, 0.06, 0.22)
	for row in range(r0, r1 + 1):
		for q in range(q0, q1 + 1):
			var id := row * hx.cols + q
			var c := hx.corners(id)
			c.append(c[0])
			draw_polyline(c, line, 0.8 * k)
			if world.terrain[id] > 0.0:
				draw_circle(hx.centre(id), 0.9 * k, Color(0.1, 0.08, 0.06, 0.4))

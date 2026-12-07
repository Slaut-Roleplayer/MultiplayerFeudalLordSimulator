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
var _drawn_roads := -1
var _since := 0.0


func _process(delta: float) -> void:
	# redraw when a road season added roads, and now and then while traffic is shown
	_since += delta
	if sim != null and (sim.roads_built != _drawn_roads or (show_traffic and _since > 1.0)):
		_drawn_roads = sim.roads_built
		_since = 0.0
		queue_redraw()


func _draw() -> void:
	if sim == null:
		return
	var roads := sim.world.roads
	var k := 1.0 / zoom
	var w := maxf(2.2, 1.3 * k)
	if show_traffic:
		_draw_traffic(k)
	for e in roads.edges:
		draw_line(roads.node_pos(e.x), roads.node_pos(e.y), ROAD_EDGE, w + 1.6 * k, true)
	for e in roads.edges:
		draw_line(roads.node_pos(e.x), roads.node_pos(e.y), ROAD, w, true)
	for e in roads.edges:
		for id in [e.x, e.y]:
			if roads.bridges.has(id):
				var a := roads.node_pos(e.x)
				var b := roads.node_pos(e.y)
				var mid := roads.node_pos(id)
				var dir := (b - a).normalized()
				var side := Vector2(-dir.y, dir.x) * (w * 0.9 + 1.0 * k)
				var half := dir * 4.0
				draw_line(mid - half + side, mid + half + side, BRIDGE, 1.2 * k, true)
				draw_line(mid - half - side, mid + half - side, BRIDGE, 1.2 * k, true)


func _draw_traffic(_k: float) -> void:
	var world := sim.world
	# scale to the busy cells (95th percentile), not to the single busiest one
	var vals := PackedFloat32Array()
	for h in sim.heat:
		if h > 0.0:
			vals.append(h)
	if vals.is_empty():
		return
	vals.sort()
	var top := maxf(0.001, vals[int(vals.size() * 0.95)])
	var cell := world.cell_px
	for i in sim.heat.size():
		var h := sim.heat[i]
		if h <= 0.0:
			continue
		var a := clampf(h / top, 0.2, 0.9)
		var p := Vector2(i % world.nav_size.x, i / world.nav_size.x) * cell
		draw_rect(Rect2(p, Vector2(cell, cell)), Color(HEAT, a))
	var ftop := 0.0
	for c in sim.crossings:
		ftop = maxf(ftop, sim.crossings[c])
	for c in sim.crossings:
		var p := (Vector2(c % world.nav_size.x, c / world.nav_size.x) + Vector2(0.5, 0.5)) * cell
		draw_circle(p, 2.0 + 6.0 * sqrt(sim.crossings[c] / ftop), Color(FORD, 0.8))

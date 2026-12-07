class_name RoadNetwork
extends RefCounted
## Roads as a graph. Each node sits in one navigation cell (id = y * width + x) but not at its
## centre: a fixed random offset per cell keeps roads off the grid. Edges join consecutive
## cells of the paths roads were built along. A group is "on the road" only while it moves
## along these edges, not merely because it stands in a road cell.

var width := 0
var cell_px := 10.0
var astar := AStar2D.new()
var edges: Array[Vector2i] = [] # pairs of node ids, for drawing and saving
var bridges := {} # node id -> river class
var length_px := 0.0


func setup(p_width: int, p_cell_px: float) -> void:
	width = p_width
	cell_px = p_cell_px


func node_count() -> int:
	return astar.get_point_count()


func has_node(id: int) -> bool:
	return astar.has_point(id)


## Where a road node sits: inside its cell, off-centre, the same every time.
func node_pos(id: int) -> Vector2:
	var x := id % width
	var y := id / width
	var h := hash(id * 2654435761)
	var ox := float(h & 0xff) / 255.0 - 0.5
	var oy := float((h >> 8) & 0xff) / 255.0 - 0.5
	return Vector2(x + 0.5 + ox * 0.6, y + 0.5 + oy * 0.6) * cell_px


## Adds a road along a chain of cells. `weights` gives the travel-time factor of each cell
## on the road; `rivers` the river class of each cell (a bridge is built where it is > 0).
func add_path(cells: PackedInt32Array, weights: PackedFloat32Array, rivers: PackedByteArray) -> void:
	for i in cells.size():
		var id := cells[i]
		if not astar.has_point(id):
			astar.add_point(id, node_pos(id), weights[i])
		if rivers[i] >= 2:
			bridges[id] = int(rivers[i])
		if i > 0 and not astar.are_points_connected(cells[i - 1], id):
			astar.connect_points(cells[i - 1], id)
			edges.append(Vector2i(cells[i - 1], id))
			length_px += node_pos(cells[i - 1]).distance_to(node_pos(id))


## The road node closest to a point, searching up to `radius` cells around it; -1 if none.
func nearest(p: Vector2, radius: int) -> int:
	if node_count() == 0:
		return -1
	var c := Vector2i(int(p.x / cell_px), int(p.y / cell_px))
	var best := -1
	var best_d := INF
	for r in range(0, radius + 1):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dy) != r:
					continue
				var x := c.x + dx
				var y := c.y + dy
				if x < 0 or y < 0 or x >= width:
					continue
				var id := y * width + x
				if astar.has_point(id):
					var d := node_pos(id).distance_squared_to(p)
					if d < best_d:
						best_d = d
						best = id
		if best >= 0:
			return best # nearest ring found: good enough
	return best


## Node ids along the road from one node to another; empty if they aren't connected.
func route(a: int, b: int) -> PackedInt64Array:
	return astar.get_id_path(a, b)


func to_dict() -> Dictionary:
	var nodes := []
	for id in astar.get_point_ids():
		nodes.append([id, snappedf(astar.get_point_weight_scale(id), 0.01)])
	var e := []
	for pair in edges:
		e.append([pair.x, pair.y])
	var b := []
	for id in bridges:
		b.append([id, bridges[id]])
	return {"width": width, "nodes": nodes, "edges": e, "bridges": b}


func from_dict(d: Dictionary) -> void:
	for n in d.get("nodes", []):
		var id := int(n[0])
		astar.add_point(id, node_pos(id), float(n[1]))
	for e in d.get("edges", []):
		var a := int(e[0])
		var b := int(e[1])
		if astar.has_point(a) and astar.has_point(b) and not astar.are_points_connected(a, b):
			astar.connect_points(a, b)
			edges.append(Vector2i(a, b))
			length_px += node_pos(a).distance_to(node_pos(b))
	for br in d.get("bridges", []):
		bridges[int(br[0])] = int(br[1])

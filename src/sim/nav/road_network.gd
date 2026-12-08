class_name RoadNetwork
extends RefCounted
## Roads as a chain of hexes. Each node is a hex (same id as HexGrid) and sits at that hex's
## offset centre point, so roads wander instead of following the grid. Edges join neighbouring
## hexes along the paths roads were built on. A group is "on the road" only while it moves
## along these edges, not merely because it stands in a road hex.

var hex: HexGrid
var astar := AStar2D.new()
var edges: Array[Vector2i] = [] # pairs of hex ids, for drawing and saving
var bridges := {} # hex id -> river class
var length_px := 0.0


func setup(p_hex: HexGrid) -> void:
	hex = p_hex


func node_count() -> int:
	return astar.get_point_count()


func has_node(id: int) -> bool:
	return astar.has_point(id)


func node_pos(id: int) -> Vector2:
	return hex.centre(id)


## Adds a road along a chain of neighbouring hexes. `weights` gives the travel-time factor
## of each hex on the road; `rivers` the river class of each (a bridge where it is 2 or more).
func add_path(hexes: PackedInt64Array, weights: PackedFloat32Array, rivers: PackedByteArray) -> void:
	for i in hexes.size():
		var id := hexes[i]
		if not astar.has_point(id):
			astar.add_point(id, node_pos(id), weights[i])
		if rivers[i] >= 2:
			bridges[id] = int(rivers[i])
		if i > 0 and not astar.are_points_connected(hexes[i - 1], id):
			astar.connect_points(hexes[i - 1], id)
			edges.append(Vector2i(hexes[i - 1], id))
			length_px += node_pos(hexes[i - 1]).distance_to(node_pos(id))


## The road hex closest to a point, within `radius` hexes of it; -1 if none.
func nearest(p: Vector2, radius: int) -> int:
	if node_count() == 0:
		return -1
	var at := hex.id_at(p)
	if at < 0:
		return -1
	var best := -1
	var best_d := INF
	for id in hex.within(at, radius):
		if astar.has_point(id):
			var d := node_pos(id).distance_squared_to(p)
			if d < best_d:
				best_d = d
				best = id
	return best


## The network as continuous lines from junction to junction (or dead end), smoothed:
## what is drawn on the map. Rebuilt on demand after roads are added.
func polylines(passes := 3) -> Array[PackedVector2Array]:
	var adj := {}
	for e in edges:
		if not adj.has(e.x):
			adj[e.x] = []
		if not adj.has(e.y):
			adj[e.y] = []
		adj[e.x].append(e.y)
		adj[e.y].append(e.x)
	var used := {}
	var out: Array[PackedVector2Array] = []
	var key := func(a: int, b: int) -> Vector2i: return Vector2i(mini(a, b), maxi(a, b))
	# start from junctions and dead ends, walk through nodes that have exactly two roads
	var starts := []
	for id in adj:
		if adj[id].size() != 2:
			starts.append(id)
	starts.append_array(adj.keys()) # then whatever is left (loops)
	for a in starts:
		for b in adj[a]:
			if used.has(key.call(a, b)):
				continue
			var chain := [a, b]
			used[key.call(a, b)] = true
			var prev: int = a
			var cur: int = b
			while adj[cur].size() == 2:
				var nxt: int = adj[cur][0] if adj[cur][0] != prev else adj[cur][1]
				if used.has(key.call(cur, nxt)):
					break
				used[key.call(cur, nxt)] = true
				chain.append(nxt)
				prev = cur
				cur = nxt
			var pts := PackedVector2Array()
			for id in chain:
				pts.append(node_pos(id))
			out.append(smooth(pts, passes))
	return out


## Chaikin corner cutting; both ends stay where they are.
static func smooth(pts: PackedVector2Array, passes: int) -> PackedVector2Array:
	var out := pts
	for p in passes:
		if out.size() < 3:
			return out
		var sm := PackedVector2Array([out[0]])
		for i in out.size() - 1:
			sm.append(out[i].lerp(out[i + 1], 0.25))
			sm.append(out[i].lerp(out[i + 1], 0.75))
		sm.append(out[out.size() - 1])
		out = sm
	return out


## Hex ids along the road from one node to another; empty if they aren't connected.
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
	return {"grid": "hex", "cols": hex.cols, "nodes": nodes, "edges": e, "bridges": b}


func from_dict(d: Dictionary) -> void:
	if d.get("grid", "") != "hex" or int(d.get("cols", 0)) != hex.cols:
		push_warning("roads.json was made for another grid; starting without roads")
		return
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

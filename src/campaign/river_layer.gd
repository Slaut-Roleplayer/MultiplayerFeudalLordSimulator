class_name RiverLayer
extends Node2D
## Rivers, drawn as smooth lines through the centre points of their hexes. Each ends at the
## centre of the lake or sea hex it flows into, and has that water's exact colour, so the
## join can't be seen. A tributary takes the colour of the river it joins.

const WIDTH := {2: 0.5, 3: 0.85, 4: 1.3} # map pixels, by river class (a hex is about 6 wide)
const MIN_SCREEN := 1.0 # never thinner than this many screen pixels

var world: WorldData
var zoom := 1.0:
	set(v):
		zoom = v
		queue_redraw()
var rivers: Array = [] # {points: PackedVector2Array, classes: PackedByteArray, colour: Color}


func setup(p_world: WorldData) -> void:
	world = p_world
	var mat := ShaderMaterial.new()
	mat.shader = load("res://src/campaign/river.gdshader")
	mat.set_shader_parameter("unit", world.cell_px)
	material = mat
	var data: Dictionary = WorldData._read_json(WorldData.RIVERS_PATH)
	var chains: Array = data.get("rivers", [])
	var hx := world.hex
	var by_hex := {} # hex -> river index, to find what a tributary joins
	for i in chains.size():
		for h in chains[i]["hexes"]:
			if not by_hex.has(int(h)):
				by_hex[int(h)] = i
	var colours := []
	colours.resize(chains.size())
	for i in chains.size():
		var c: Dictionary = chains[i]
		var hexes: Array = c["hexes"]
		var last := int(hexes[hexes.size() - 1])
		match c["ends"]:
			"sea", "lake":
				var kind := int(world.water[last])
				colours[i] = MapLayer.water_colour(world, kind if kind > 0 else 2, hx.base_centre(last))
			_:
				colours[i] = null
	# tributaries: the colour of the river they flow into
	for pass_i in 8:
		for i in chains.size():
			if colours[i] == null:
				var hexes: Array = chains[i]["hexes"]
				var parent: int = by_hex.get(int(hexes[hexes.size() - 1]), -1)
				if chains[i]["ends"] == "river" and parent >= 0 and parent != i and colours[parent] != null:
					colours[i] = colours[parent]
	for i in chains.size():
		var hexes: Array = chains[i]["hexes"]
		var pts := PackedVector2Array()
		for k in hexes.size():
			var h := int(hexes[k])
			# the mouth: the very centre of the water hex, always inside the water
			var at_mouth: bool = k == hexes.size() - 1 and chains[i]["ends"] in ["sea", "lake"]
			pts.append(hx.base_centre(h) if at_mouth else hx.centre(h))
		var cls := PackedByteArray()
		for v in chains[i]["classes"]:
			cls.append(int(v))
		var smooth := _chaikin(pts, 4)
		rivers.append({"points": smooth, "classes": cls, "n": pts.size(), "colour": colours[i] if colours[i] != null else MapLayer.LAKE})
	queue_redraw()


func _draw() -> void:
	for r in rivers:
		var pts: PackedVector2Array = r["points"]
		var cls: PackedByteArray = r["classes"]
		var n: int = r["n"]
		# split into runs of one width, widening downstream
		var start := 0
		for i in range(1, pts.size()):
			var a := _class_at(cls, n, pts.size(), start)
			var b := _class_at(cls, n, pts.size(), i)
			if b != a or i == pts.size() - 1:
				var run := pts.slice(start, i + 1)
				if run.size() >= 2:
					draw_polyline(run, r["colour"], maxf(WIDTH.get(a, 0.5), MIN_SCREEN / zoom), true)
				start = i


## River class at point i of the smoothed line (the line has more points than hexes).
static func _class_at(cls: PackedByteArray, n_hex: int, n_pts: int, i: int) -> int:
	var k := clampi(int(float(i) / maxf(1.0, n_pts - 1) * (n_hex - 1) + 0.5), 0, cls.size() - 1)
	return mini(4, maxi(2, cls[k]))


## Chaikin corner cutting; keeps both ends exactly where they are.
static func _chaikin(pts: PackedVector2Array, passes: int) -> PackedVector2Array:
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

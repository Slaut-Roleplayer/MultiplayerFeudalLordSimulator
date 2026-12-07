class_name MapLayer
extends Node2D
## The map itself: painted live by hex_map.gdshader from the world's hex data, so it is sharp
## at any zoom and shows exactly the hexes the game moves on.

## Biome colours, by biome id of the source world (see nav.json "biome_names").
const PALETTE := [
	Color8(39, 72, 96), Color8(61, 104, 128), Color8(78, 124, 146), Color8(150, 186, 184),
	Color8(232, 236, 238), Color8(164, 168, 146), Color8(82, 108, 74), Color8(166, 166, 120),
	Color8(86, 122, 66), Color8(66, 106, 70), Color8(146, 163, 92), Color8(186, 173, 114),
	Color8(217, 196, 143), Color8(230, 223, 205), Color8(168, 154, 100), Color8(184, 175, 101),
	Color8(70, 118, 60), Color8(52, 96, 52), Color8(108, 126, 90), Color8(142, 152, 112),
	Color8(210, 208, 200), Color8(200, 0, 200), Color8(200, 0, 200), Color8(200, 0, 200),
]
const LAKE := Color(0.31, 0.49, 0.58)
const SALT := Color(0.58, 0.72, 0.72)
const SEA_SHALLOW := Color(0.30, 0.48, 0.58)
const SEA_DEEP := Color(0.12, 0.25, 0.37)

var world: WorldData


func setup(p_world: WorldData) -> void:
	world = p_world
	var hx := world.hex
	var data := Image.create(hx.cols, hx.rows, false, Image.FORMAT_RGBA8)
	for i in hx.count():
		data.set_pixel(i % hx.cols, i / hx.cols, Color8(world.biome[i], world.water[i], world.river[i], 255))
	var rel := Image.create(world.relief_size.x, world.relief_size.y, false, Image.FORMAT_RF)
	for y in world.relief_size.y:
		for x in world.relief_size.x:
			rel.set_pixel(x, y, Color((world.relief[y * world.relief_size.x + x] + 10000.0) / 20000.0, 0, 0))
	var mat := ShaderMaterial.new()
	mat.shader = load("res://src/campaign/hex_map.gdshader")
	mat.set_shader_parameter("hexdata", ImageTexture.create_from_image(data))
	mat.set_shader_parameter("relief", ImageTexture.create_from_image(rel))
	mat.set_shader_parameter("grid", Vector2(hx.cols, hx.rows))
	mat.set_shader_parameter("unit", hx.unit)
	mat.set_shader_parameter("squash", hx.squash)
	mat.set_shader_parameter("row_h", hx.row_h)
	mat.set_shader_parameter("relief_px", Vector2(world.relief_size))
	mat.set_shader_parameter("relief_res", world.relief_res)
	var pal := PackedVector3Array()
	for c in PALETTE:
		pal.append(Vector3(c.r, c.g, c.b))
	mat.set_shader_parameter("palette", pal)
	for k in [["lake_col", LAKE], ["salt_col", SALT], ["sea_shallow", SEA_SHALLOW], ["sea_deep", SEA_DEEP]]:
		var c: Color = k[1]
		mat.set_shader_parameter(k[0], Vector3(c.r, c.g, c.b))
	material = mat
	queue_redraw()


func _draw() -> void:
	if world != null:
		draw_rect(Rect2(Vector2.ZERO, world.map_size), Color.WHITE)


## The colour of open water at a point, as the shader paints it (before the paper texture).
static func water_colour(world: WorldData, kind: int, p: Vector2) -> Color:
	match kind:
		2:
			return LAKE
		3:
			return SALT
	var depth := clampf(-world.elevation_at(p) / 2200.0, 0.0, 1.0)
	return SEA_SHALLOW.lerp(SEA_DEEP, smoothstep(0.0, 1.0, depth))

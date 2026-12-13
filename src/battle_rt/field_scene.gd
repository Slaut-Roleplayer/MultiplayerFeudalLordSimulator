class_name FieldScene
extends Node3D
## A battlefield (BattleTerrain) built in 3D with Terrain3D (addons/terrain_3d, MIT): our
## heights, the ground painted with the kind's textures (assets/battle/ground, CC0 from
## ambientCG; realtime.json "fields" ground / under_trees / marsh_ground; rock on steep
## slopes), trees, plants and rocks placed with Terrain3D's instancer (assets/battle/nature,
## CC0 from Quaternius; "fields" trees_drawn, undergrowth, scatter, boulders), lit by a sun. RTView draws a photo of it taken from straight above (photo());
## tests/field_views.gd looks at it from other angles. 1 unit = 1 metre; the field's px
## (x, y) is at (x, 0, y) x metres_per_px.

const TEXTURES := ["grass", "sand", "dry", "forest_floor", "mud", "scree", "rock", "snow"]
const DIR := "res://assets/battle/ground/"
const NATURE := "res://assets/battle/nature/"

var field: BattleTerrain
var terrain: Terrain3D
var size_m := Vector2.ZERO # the field in metres
var exag := 1.0 # heights shown times this (views only; set before adding to the tree)
var spacing := 4.0 # metres between Terrain3D's vertices (realtime.json fields vertex_spacing)
var _tree_assets: Array[Terrain3DMeshAsset] = []
var trees_out: Array[Dictionary] = [] # each tree: {model, pos (metres), angle (about up), scale}


static func build(t: BattleTerrain) -> FieldScene:
	var s := FieldScene.new()
	s.field = t
	s.size_m = t.size * t.m_per_px
	return s


func _ready() -> void:
	terrain = Terrain3D.new()
	terrain.name = "Terrain3D"
	spacing = float(BattleTerrain.fields()["vertex_spacing"])
	terrain.region_size = Terrain3D.SIZE_256
	terrain.vertex_spacing = spacing
	add_child(terrain)
	terrain.material.world_background = Terrain3DMaterial.NONE
	terrain.material.auto_shader_enabled = false
	# soft blends between textures (Terrain3D's own default is sharper, by texture height)
	terrain.material.set_shader_param("blend_sharpness", float(BattleTerrain.fields()["blend_sharpness"]))
	for i in TEXTURES.size():
		var ta := Terrain3DTextureAsset.new()
		ta.name = TEXTURES[i]
		ta.albedo_texture = load(DIR + TEXTURES[i] + "_alb_ht.png")
		ta.normal_texture = load(DIR + TEXTURES[i] + "_nrm_rgh.png")
		ta.uv_scale = 0.25 * spacing # a texture every 4 m
		ta.albedo_color = Color(String(BattleTerrain.fields()["tints"].get(TEXTURES[i], "ffffff")))
		# each repeat of the texture turned and shifted a little, so no grid of copies shows
		ta.detiling_rotation = float(BattleTerrain.fields()["detiling"][0])
		ta.detiling_shift = float(BattleTerrain.fields()["detiling"][1])
		terrain.assets.set_texture_asset(i, ta)
	var imgs := _maps()
	terrain.data.import_images([imgs[0], imgs[1], imgs[2]], Vector3.ZERO, 0.0, exag)
	_flora()
	if field.river > 0:
		_water()
	if field.siege != null:
		SiegeScene.add(self, field, exag)
	FieldScene.light(self, true)


## The trees seen, or only their shadows on the ground (RTView photographs the ground under
## them, then draws them over the men).
func trees_seen(on: bool) -> void:
	for ma in _tree_assets:
		ma.cast_shadows = RenderingServer.SHADOW_CASTING_SETTING_ON if on else RenderingServer.SHADOW_CASTING_SETTING_SHADOWS_ONLY


## The field's sun and sky into parent (sky false: no background, for pictures cut out of it).
static func light(parent: Node, sky: bool) -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35.0, -140.0, 0.0)
	sun.light_energy = 0.85
	sun.shadow_enabled = true
	parent.add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR if sky else Environment.BG_CLEAR_COLOR
	env.environment.background_color = Color(0.6, 0.68, 0.78)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.7, 0.75, 0.85)
	env.environment.ambient_light_energy = 0.55 # shade not black
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	parent.add_child(env)


## The height map (metres, one pixel every `spacing` metres), the control map (which texture
## where) and the colour map (hill shading), over Terrain3D's regions (256 pixels square),
## with holes beyond the field.
func _maps() -> Array:
	var f := BattleTerrain.fields()
	var spec := field.spec
	var vs := spacing
	var w := int(ceil(size_m.x / vs))
	var h := int(ceil(size_m.y / vs))
	var iw := int(ceil(w / 256.0)) * 256
	var ih := int(ceil(h / 256.0)) * 256
	var hi := Image.create_empty(iw, ih, false, Image.FORMAT_RF)
	var ci := Image.create_empty(iw, ih, false, Image.FORMAT_RF)
	ci.fill(Color(Terrain3DUtil.as_float(Terrain3DUtil.enc_hole(true)), 0, 0, 1))
	# the colour map: soft hill shading from our heights (lit from the north-west, darker in
	# the hollows), so the hills read from straight above
	var co := Image.create_empty(iw, ih, false, Image.FORMAT_RGBA8)
	co.fill(Color(1, 1, 1, 0.5))
	var light := Vector3(-0.6, 0.55, -0.6).normalized()
	var lo := INF
	var top := -INF
	for v in field.height:
		lo = minf(lo, v)
		top = maxf(top, v)
	var span := maxf(1.0, top - lo)
	var base := TEXTURES.find(String(spec.get("ground", "grass")))
	var under := TEXTURES.find(String(spec.get("under_trees", "forest_floor")))
	var wet := TEXTURES.find(String(spec.get("marsh_ground", "mud")))
	var river_bed := TEXTURES.find("mud")
	var rock := TEXTURES.find("rock")
	var scree := TEXTURES.find("scree")
	var steep := float(f["rock_slope"])
	var noise := FastNoiseLite.new()
	noise.frequency = 0.05
	var edge := FastNoiseLite.new()
	edge.frequency = 0.12
	edge.seed = 3
	var d := vs # metres either side for the slope
	# patches of other ground on the open field (the kind's patches: texture -> share), each
	# where its own noise passes the level that leaves that share of the field above it
	var patches := []
	var pi := 0
	for tex in spec.get("patches", {}):
		var pn := FastNoiseLite.new()
		pn.seed = field.seed + 200 + pi
		pn.frequency = 1.0 / float(f["patch_scale"])
		pn.fractal_octaves = 2
		pi += 1
		var samples := []
		var sr := RandomNumberGenerator.new()
		sr.seed = field.seed + pi
		for k in 1500:
			samples.append(pn.get_noise_2d(sr.randf() * size_m.x, sr.randf() * size_m.y))
		samples.sort()
		var level: float = samples[int(clampf(1.0 - float(spec["patches"][tex]), 0.0, 0.999) * samples.size())]
		patches.append([TEXTURES.find(String(tex)), pn, level])
	# the ground's colour drifting over hundreds of metres (greener, more yellow), and
	# lighter on crests, darker in hollows
	var drift := FastNoiseLite.new()
	drift.seed = field.seed + 300
	drift.frequency = 1.0 / float(f["colour_drift_scale"])
	drift.fractal_octaves = 2
	var fine := FastNoiseLite.new()
	fine.seed = field.seed + 301
	fine.frequency = 1.0 / 40.0
	var hue := float(spec.get("colour_drift", f["colour_drift"]))
	var crest := float(f["crest_light"])
	for y in h:
		for x in w:
			var p := Vector2(x, y) * vs
			var e := field.height_at(p)
			hi.set_pixel(x, y, Color(e, 0, 0, 1))
			var id := base
			var over := base
			var blend := 0
			# soft, ragged edges to the woods and the marsh
			var jag := edge.get_noise_2d(p.x, p.y) * 0.3
			if field.river > 0 and field.water[field._idx(p)] > 0:
				id = river_bed
			elif field.siege != null and _street_near(p):
				id = TEXTURES.find("dry") # streets and squares: bare, trodden earth
			elif field.cover_at(field.trees, p) + jag > 0.5:
				id = under
			elif field.cover_at(field.marsh, p) + jag > 0.5:
				id = wet
			var s := (field.height_at(p + Vector2(d, 0)) - e) / d
			var s2 := (field.height_at(p + Vector2(0, d)) - e) / d
			var slope := Vector2(s, s2).length() + noise.get_noise_2d(p.x, p.y) * 0.08
			for pa in patches:
				var pv: float = (pa[1] as FastNoiseLite).get_noise_2d(p.x, p.y) + jag * 0.2
				if id == base and pv > float(pa[2]):
					over = pa[0]
					blend = clampi(int((pv - float(pa[2])) / float(f["patch_soft"]) * 255.0), 0, int(f["patch_most"]))
			if slope > steep:
				over = rock
				blend = clampi(int((slope - steep) / steep * 400.0), 0, 255)
			elif slope > steep * 0.7 and field.spec.get("scree", false):
				over = scree
				blend = clampi(int((slope - steep * 0.7) / (steep * 0.3) * 200.0), 0, 200)
			var nrm := Vector3(-s * 2.5, 1.0, -s2 * 2.5).normalized()
			var lit := clampf(0.8 + (nrm.dot(light) - light.y) * 0.7, 0.7, 1.12) * (0.9 + 0.1 * (e - lo) / span)
			# a crest stands above the ground about it, a hollow below
			var round_e := (field.height_at(p + Vector2(20, 0)) + field.height_at(p - Vector2(20, 0)) + field.height_at(p + Vector2(0, 20)) + field.height_at(p - Vector2(0, 20))) * 0.25
			lit *= 1.0 + clampf((e - round_e) * crest, -0.08, 0.08) + fine.get_noise_2d(p.x, p.y) * 0.04
			var tone := drift.get_noise_2d(p.x, p.y) * hue
			co.set_pixel(x, y, Color(lit * (1.0 + tone), lit * (1.0 + tone * 0.35), lit * (1.0 - tone * 1.2), 0.5))
			var bits := Terrain3DUtil.enc_base(id) | Terrain3DUtil.enc_overlay(over) | Terrain3DUtil.enc_blend(blend)
			ci.set_pixel(x, y, Color(Terrain3DUtil.as_float(bits), 0, 0, 1))
	# beyond the field (holes) the edge heights carry on, so no cliff shows at its edge
	for y in ih:
		for x in iw:
			if x >= w or y >= h:
				hi.set_pixel(x, y, hi.get_pixel(mini(x, w - 1), mini(y, h - 1)))
	return [hi, ci, co]


## A street or square of a besieged settlement under this vertex (or half a cell round it).
func _street_near(p: Vector2) -> bool:
	var s := field.siege
	if s.street.is_empty():
		return false
	for o in [Vector2.ZERO, Vector2(1.5, 0), Vector2(-1.5, 0), Vector2(0, 1.5), Vector2(0, -1.5)]:
		var i := s.idx(p + o)
		if i >= 0 and s.street[i] != 0:
			return true
	return false


## The river's surface: a strip along its course, a little wider than its bed.
func _water() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := field.river_width * 0.5 + 3.0
	for y in field.rows - 1:
		var a := Vector2(field.river_x[y], y * field.cell)
		var b := Vector2(field.river_x[y + 1], (y + 1) * field.cell)
		var la := field.water_level[y] * exag
		var lb := field.water_level[y + 1] * exag
		var q := [Vector3(a.x - half, la, a.y), Vector3(a.x + half, la, a.y), Vector3(b.x + half, lb, b.y), Vector3(b.x - half, lb, b.y)]
		for i in [0, 2, 1, 0, 3, 2]:
			st.set_normal(Vector3.UP)
			st.add_vertex(q[i])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.22, 0.34, 0.42, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.15
	mat.metallic_specular = 0.8
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## Trees in the woods, plants under them and about, rocks on steep slopes and scattered.
func _flora() -> void:
	var f := BattleTerrain.fields()
	var spec := field.spec
	var rng := RandomNumberGenerator.new()
	rng.seed = field.seed + 101
	var ids := {} # model -> mesh asset id
	var xforms := {} # id -> Array[Transform3D]
	var cell := field.cell
	var cm := cell * field.m_per_px # a cell in metres
	var trees: Dictionary = spec.get("trees_drawn", {})
	var under: Dictionary = spec.get("undergrowth", {})
	var rocks := {"Rock_Medium_1": 1.0, "Rock_Medium_2": 1.0, "Rock_Medium_3": 1.0}
	var steep := float(f["rock_slope"]) * float(f["outcrop_slope"])
	var lone := {}
	for i in field.lone:
		lone[i] = true
	# clusters of rocks breaking through the open ground (per square kilometre)
	var clusters := int(round(float(spec.get("rock_clusters", 0.0)) * size_m.x * size_m.y / 1e6 * (float(f["rough_boulders"]) if field.rough else 1.0)))
	for c in clusters:
		var at := Vector2(rng.randf() * field.size.x, rng.randf() * field.size.y)
		if field.wooded(at) or (field.river > 0 and field.water[field._idx(at)] > 0):
			continue
		for k in rng.randi_range(3, 8):
			var q := at + Vector2.from_angle(rng.randf() * TAU) * rng.randf() * 12.0
			if q.x >= 0.0 and q.y >= 0.0 and q.x < field.size.x and q.y < field.size.y:
				_put(ids, xforms, _pick(rocks, rng), q, f["rock_size"], rng)
	for y in field.rows:
		for x in field.cols:
			var p := (Vector2(x, y) + Vector2(rng.randf(), rng.randf())) * cell
			if p.x >= field.size.x or p.y >= field.size.y:
				continue
			# nothing growing in a besieged settlement's streets or on its defences
			if field.siege != null and (field.siege.depth(p) > 0 or field.siege.blocked(p) or field.siege.up_at(p) > 0.0):
				continue
			if field.trees[y * field.cols + x] == 1:
				if not trees.is_empty() and (lone.has(y * field.cols + x) or rng.randf() < float(f["tree_chance"])):
					_put(ids, xforms, _pick(trees, rng), p, f["tree_size"], rng, true)
				if not under.is_empty() and rng.randf() < float(f["undergrowth_chance"]):
					_put(ids, xforms, _pick(under, rng), p + Vector2(rng.randf_range(-4, 4), rng.randf_range(-4, 4)), f["plant_size"], rng)
			else:
				var s := (field.height_at(p + Vector2(4, 0)) - field.height_at(p - Vector2(4, 0))) / (8.0 * field.m_per_px)
				var s2 := (field.height_at(p + Vector2(0, 4)) - field.height_at(p - Vector2(0, 4))) / (8.0 * field.m_per_px)
				if spec.get("outcrops", true) and Vector2(s, s2).length() > steep and rng.randf() < float(f["outcrop_chance"]):
					_put(ids, xforms, _pick(rocks, rng), p, f["rock_size"], rng)
				# per hectare, over a cell's share of one
				var ha := cm * cm / 10000.0
				if not under.is_empty() and rng.randf() < float(spec.get("scatter", 0.0)) * ha:
					_put(ids, xforms, _pick(under, rng), p, f["plant_size"], rng)
				var boulders := float(spec.get("boulders", 0.0)) * (float(f["rough_boulders"]) if field.rough else 1.0)
				if rng.randf() < boulders * ha:
					_put(ids, xforms, _pick(rocks, rng), p, f["rock_size"], rng)
	for id in xforms:
		var arr: Array[Transform3D] = []
		arr.assign(xforms[id])
		terrain.instancer.add_transforms(id, arr)


func _put(ids: Dictionary, xforms: Dictionary, model: String, p: Vector2, size: Array, rng: RandomNumberGenerator, tree := false) -> void:
	if not ids.has(model):
		var ma := Terrain3DMeshAsset.new()
		ma.name = model
		if tree:
			_tree_assets.append(ma)
		ma.scene_file = load(NATURE + model + ".gltf")
		# seen from anywhere over the field (the camera for the overhead photo is high up)
		for i in ma.get_lod_count():
			ma.set("lod%d_range" % i, 4000.0)
		var id := ids.size()
		terrain.assets.set_mesh_asset(id, ma)
		ids[model] = id
		xforms[id] = []
	var at := Vector3(p.x * field.m_per_px, field.height_at(p) * exag - 0.2, p.y * field.m_per_px)
	var sc := rng.randf_range(float(size[0]), float(size[1]))
	var turn := rng.randf() * TAU
	var b := Basis(Vector3.UP, turn).scaled(Vector3.ONE * sc)
	xforms[ids[model]].append(Transform3D(b, at))
	if tree:
		trees_out.append({"model": model, "pos": Vector2(at.x, at.z), "angle": turn, "scale": sc})


static func _pick(weights: Dictionary, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for k in weights:
		total += float(weights[k])
	var x := rng.randf() * total
	for k in weights:
		x -= float(weights[k])
		if x <= 0.0:
			return k
	return weights.keys()[0]


## The field from straight above, `px` pixels across its width, for RTView to draw under the
## men. Awaits a frame or two: call with await, from inside the tree.
static func photo(t: BattleTerrain, parent: Node, px: int) -> Image:
	var vp := SubViewport.new()
	var size_m := t.size * t.m_per_px
	vp.size = Vector2i(px, int(px * size_m.y / size_m.x))
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.own_world_3d = true
	parent.add_child(vp)
	var scene := FieldScene.build(t)
	vp.add_child(scene)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = size_m.y # orthographic size is the height of the view
	cam.far = 2000.0
	vp.add_child(cam)
	cam.position = Vector3(size_m.x * 0.5, 500.0, size_m.y * 0.5)
	cam.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	cam.current = true
	for i in 4:
		await parent.get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	return img

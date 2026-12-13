extends SceneTree
## Bakes top-down sprite sheets of soldiers (and horses) from the Quaternius models:
##   godot --rendering-driver opengl3 --script res://tools/bake.gd -- --test

const PX := 160 # pixels a frame (previews)
const OUT_PX := 192 # pixels a frame in the baked sheets
const SS := 2 # sheets are rendered SS times bigger and shrunk: smooth edges
var _ss := 1
const FRAME_M := 2.8 # metres a frame covers
const HAND_FIX := 0.4 # an item in the hand: 40 (its centimetres) / 100 (the bone's scale)

var vp: SubViewport
var cam: Camera3D
var stage: Node3D
var lib := AnimationLibrary.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	_setup()
	for f in ["res://src/UAL1_Standard.glb", "res://src/UAL2_Standard.glb"]:
		var s: Node = (load(f) as PackedScene).instantiate()
		var ap: AnimationPlayer = s.get_node("AnimationPlayer")
		for n in ap.get_animation_list():
			lib.add_animation(n, ap.get_animation(n))
		s.free()
	for k in args:
		if k.begins_with("rot_"):
			var v := String(args[k]).split(",")
			gear_rot[k.trim_prefix("rot_")] = Vector3(float(v[0]), float(v[1]), float(v[2]))
		if k.begins_with("at_"):
			var v2 := String(args[k]).split(",")
			gear_at[k.trim_prefix("at_")] = Vector3(float(v2[0]), float(v2[1]), float(v2[2]))
	if args.has("test"):
		await _test()
	if args.has("preview"):
		await _preview(String(args["preview"]))
	if args.has("all"):
		await _all(String(args.get("out", "/tmp/men")))
	quit()


func _setup() -> void:
	vp = SubViewport.new()
	vp.size = Vector2i(PX, PX)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	stage = Node3D.new()
	vp.add_child(stage)
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = FRAME_M
	cam.far = 50.0
	vp.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-65.0, -30.0, 0.0)
	sun.light_energy = 1.1
	vp.add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.8, 0.8, 0.85)
	env.environment.ambient_light_energy = 0.6
	vp.add_child(env)


## A soldier: body, outfit, weapon in the right hand. Returns [root node, players].
func _soldier(body: String, outfit: String, weapon: String, shield := false) -> Array:
	var holder := Node3D.new()
	stage.add_child(holder)
	var players: Array[AnimationPlayer] = []
	for p in [body, outfit]:
		if p == "":
			continue
		var s: Node3D = (load(p) as PackedScene).instantiate()
		holder.add_child(s)
		var ap := AnimationPlayer.new()
		s.add_child(ap)
		ap.root_node = NodePath("..")
		ap.add_animation_library("", lib)
		players.append(ap)
	if weapon != "" or shield:
		var sk: Skeleton3D = holder.get_child(0).get_node("Armature/Skeleton3D")
		if weapon != "":
			_gear(sk, weapon)
		if shield:
			_gear(sk, "shield")
	return [holder, players]


## What a man carries, where: the bone, the item (a model, or made here), and how it sits.
const GEAR := {
	"sword": {"bone": "hand_r", "model": "res://src/items/Sword.fbx", "rot": Vector3(0, 0, 0), "at": Vector3(0, 0, 0)},
	"axe": {"bone": "hand_r", "model": "res://src/items/Axe_small.fbx", "rot": Vector3(0, 0, 0), "at": Vector3(0, 0, 0)},
	"bow": {"bone": "hand_l", "model": "res://src/items/Bow_Wooden.fbx", "rot": Vector3(0, 0, 0), "at": Vector3(0, 0, 0)},
	"spear": {"bone": "hand_r", "model": "", "rot": Vector3(0, 0, 0), "at": Vector3(0, 0, 0)},
	"shield": {"bone": "lowerarm_l", "model": "", "rot": Vector3(0, 90, 0), "at": Vector3(0, 0, 0)},
}

var gear_rot := {} # overrides while trying placements (--rot_sword=x,y,z)
var gear_at := {}


func _gear(sk: Skeleton3D, what: String) -> void:
	var g: Dictionary = GEAR[what]
	var ba := BoneAttachment3D.new()
	ba.bone_name = g["bone"]
	sk.add_child(ba)
	var holder := Node3D.new()
	ba.add_child(holder)
	holder.rotation_degrees = gear_rot.get(what, g["rot"])
	holder.position = gear_at.get(what, g["at"])
	var item: Node3D
	if g["model"] != "":
		item = (load(g["model"]) as PackedScene).instantiate()
		item.scale = Vector3.ONE * HAND_FIX # the item files carry a x100 of their own
	else:
		item = _made(what)
	holder.add_child(item)


## A spear (an ash shaft, an iron head) or a round shield (wood, a boss), along +z / facing +z.
func _made(what: String) -> Node3D:
	var n := Node3D.new()
	if what == "spear":
		var shaft := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = 0.018
		c.bottom_radius = 0.018
		c.height = 2.3
		shaft.mesh = c
		shaft.rotation_degrees = Vector3(90, 0, 0)
		shaft.position = Vector3(0, 0, 0.55)
		shaft.material_override = _mat(Color(0.55, 0.42, 0.25))
		n.add_child(shaft)
		var head := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.035
		cone.height = 0.25
		head.mesh = cone
		head.rotation_degrees = Vector3(90, 0, 0)
		head.position = Vector3(0, 0, 1.82)
		head.material_override = _mat(Color(0.6, 0.62, 0.65))
		n.add_child(head)
	else:
		var disc := MeshInstance3D.new()
		var d := CylinderMesh.new()
		d.top_radius = 0.33
		d.bottom_radius = 0.33
		d.height = 0.03
		disc.mesh = d
		disc.rotation_degrees = Vector3(90, 0, 0)
		disc.material_override = _mat(Color(0.92, 0.92, 0.9))
		disc.set_meta("team", true)
		n.add_child(disc)
		var boss := MeshInstance3D.new()
		var sp := SphereMesh.new()
		sp.radius = 0.06
		sp.height = 0.08
		boss.mesh = sp
		boss.position = Vector3(0, 0, 0.02)
		boss.material_override = _mat(Color(0.45, 0.45, 0.45))
		n.add_child(boss)
	return n


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	return m


func _pose(players: Array, anim: String, t: float) -> void:
	for ap: AnimationPlayer in players:
		ap.play(anim)
		ap.seek(t, true)
		ap.pause()


var _profile := false # previews: the side row seen from his right, not his front


func _shot(from_top: bool) -> Image:
	if from_top:
		cam.position = Vector3(0, 10, 0)
		cam.rotation_degrees = Vector3(-90, 0, 0)
	else:
		cam.position = Vector3(8, 1.0, 0) if _profile else Vector3(0, 1.0, 8)
		cam.rotation_degrees = Vector3(0, 90, 0) if _profile else Vector3(0, 0, 0)
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	if _ss > 1:
		img.resize(img.get_width() / _ss, img.get_height() / _ss, Image.INTERPOLATE_LANCZOS)
	return img


# --- the sheets ---------------------------------------------------------------------

const BODIES := {
	"m_light": ["res://src/base/Superhero_Male_FullBody.gltf", "res://src/outfits/Male_Peasant.gltf"],
	"m_medium": ["res://src/base/Superhero_Male_FullBody.gltf", "res://src/outfits/Male_Ranger.gltf"],
	"f_light": ["res://src/base/Superhero_Female_FullBody.gltf", "res://src/outfits/Female_Peasant.gltf"],
	"f_medium": ["res://src/base/Superhero_Female_FullBody.gltf", "res://src/outfits/Female_Ranger.gltf"],
}
const ARMS := {
	"sword": ["sword", false], "sword_shield": ["sword", true],
	"spear": ["spear", false], "spear_shield": ["spear", true], "bow": ["bow", false],
	"unarmed": ["", false, "Punch_Cross"], # a third: the strike row's own animation
}
## Rows: name, animation (or [without a shield, with one]), loops?
const ROWS := [
	["idle", "Idle", true], ["walk", "Walk", true], ["run", "Jog_Fwd", true],
	["strike", "Sword_Attack", false], ["block", ["Sword_Block", "Idle_Shield"], true],
	["hit", "Hit_Chest", false], ["death", "Death01", false], ["ride", "Sitting_Idle", true],
	["shoot", "Pistol_Aim_Neutral", true],
]
const FRAMES := 8


func _all(out: String) -> void:
	_ss = SS
	DirAccess.make_dir_recursive_absolute(out)
	vp.size = Vector2i(OUT_PX, OUT_PX) * _ss
	var meta := {"frame_px": OUT_PX, "frame_m": FRAME_M, "frames": FRAMES, "rows": [], "sheets": [], "facing": "down"}
	meta["seconds"] = {}
	for r in ROWS:
		meta["rows"].append(r[0])
		var a0: String = r[1] if r[1] is String else r[1][0]
		meta["seconds"][r[0]] = snappedf(lib.get_animation(a0).length, 0.01)
	meta["horse"] = {"frame_px": int(OUT_PX * 1.5), "frame_m": HORSE_M * 1.4, "rows": ["idle", "walk", "run", "death"], "sheets": ["horse", "horse_white"]}
	var only := ""
	var only_arms := ""
	for a0 in OS.get_cmdline_user_args():
		if a0.begins_with("--arms="):
			only_arms = a0.trim_prefix("--arms=")
		if a0.begins_with("--only="):
			only = a0.trim_prefix("--only=")
	for b in BODIES:
		for a in ARMS:
			var key := "%s_%s" % [b, a]
			if only != "" and not key.begins_with(only):
				continue
			if only_arms != "" and a != only_arms:
				continue
			var t0 := Time.get_ticks_msec()
			await _sheet(out, key, BODIES[b], ARMS[a])
			meta["sheets"].append(key)
			print("%s: %d ms" % [key, Time.get_ticks_msec() - t0])
	# horses
	for h in ["Horse", "Horse_White"]:
		if (only != "" and not h.to_lower().begins_with(only)) or only_arms != "":
			continue
		await _horse(out, h)
		pass
	if only == "" and only_arms == "":
		FileAccess.open(out + "/men.json", FileAccess.WRITE).store_string(JSON.stringify(meta, "\t"))


func _clear_stage() -> void:
	for c in stage.get_children():
		c.free()


## One body with one kit of arms: every row, FRAMES frames; and the team mask (the shield).
func _sheet(out: String, key: String, body: Array, arms: Array) -> void:
	_clear_stage()
	var s := _soldier(body[0], body[1], arms[0], arms[1])
	var sheet := Image.create(OUT_PX * FRAMES, OUT_PX * ROWS.size(), false, Image.FORMAT_RGBA8)
	var mask := Image.create(OUT_PX * FRAMES, OUT_PX * ROWS.size(), false, Image.FORMAT_L8) if arms[1] else null
	for ri in ROWS.size():
		var r: Array = ROWS[ri]
		var anim: String = r[1] if r[1] is String else r[1][1 if arms[1] else 0]
		if r[0] == "strike" and arms.size() > 2:
			anim = arms[2]
		var length: float = lib.get_animation(anim).length
		for f in FRAMES:
			# loops: spread over the loop; one-shots: from start to end, the last frame its end
			var t: float = length * f / FRAMES if r[2] else length * f / (FRAMES - 1)
			_pose(s[1], anim, minf(t, length - 0.001))
			var img: Image = await _shot(true)
			img.convert(Image.FORMAT_RGBA8)
			sheet.blit_rect(img, Rect2i(0, 0, OUT_PX, OUT_PX), Vector2i(f * OUT_PX, ri * OUT_PX))
			if mask != null:
				_team_only(s[0], true)
				var m: Image = await _shot(true)
				_team_only(s[0], false)
				m.convert(Image.FORMAT_L8)
				mask.blit_rect(m, Rect2i(0, 0, OUT_PX, OUT_PX), Vector2i(f * OUT_PX, ri * OUT_PX))
	sheet.save_png("%s/%s.png" % [out, key])
	if mask != null:
		mask.save_png("%s/%s_team.png" % [out, key])


var _saved_mats := {}


## For the mask: the team-coloured parts white and unlit, everything else black.
func _team_only(n: Node, on: bool) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if on:
			_saved_mats[mi] = mi.material_override
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_color = Color.WHITE if mi.has_meta("team") else Color.BLACK
			mi.material_override = m
		else:
			mi.material_override = _saved_mats.get(mi)
	for c in n.get_children():
		_team_only(c, on)


## A horse: idle, walk, gallop, death; bigger frames (it is longer than a man).
func _horse(out: String, name: String) -> void:
	_clear_stage()
	var h: Node3D = (load("res://src/%s.gltf" % name) as PackedScene).instantiate()
	stage.add_child(h)
	var ap: AnimationPlayer = h.get_node("AnimationPlayer")
	ap.play("Idle")
	ap.seek(0.0, true)
	ap.pause()
	# a riding horse is about 2.4 m nose to tail: scale it so, its middle on the origin
	var box := _box(h)
	print(name, " box ", box)
	var k := HORSE_M / maxf(box.size.x, box.size.z)
	h.scale = Vector3.ONE * k
	h.position = -Vector3(box.get_center().x, 0.0, box.get_center().z) * k
	var px := int(OUT_PX * 1.5)
	vp.size = Vector2i(px, px) * _ss
	cam.size = HORSE_M * 1.4
	var rows := [["idle", "Idle", true], ["walk", "Walk", true], ["run", "Gallop", true], ["death", "Death", false]]
	var sheet := Image.create(px * FRAMES, px * rows.size(), false, Image.FORMAT_RGBA8)
	for ri in rows.size():
		var anim: String = rows[ri][1]
		var length: float = ap.get_animation(anim).length
		for f in FRAMES:
			var t: float = length * f / FRAMES if rows[ri][2] else length * f / (FRAMES - 1)
			ap.play(anim)
			ap.seek(minf(t, length - 0.001), true)
			ap.pause()
			var img: Image = await _shot(true)
			img.convert(Image.FORMAT_RGBA8)
			sheet.blit_rect(img, Rect2i(0, 0, px, px), Vector2i(f * px, ri * px))
	sheet.save_png("%s/%s.png" % [out, name.to_lower()])
	vp.size = Vector2i(OUT_PX, OUT_PX) * _ss
	cam.size = FRAME_M


## Placements by eye: each kit's gear in three poses, from above and from the side.
func _preview(what: String) -> void:
	var kits := {"sword": ["sword", true], "axe": ["axe", false], "spear": ["spear", true], "bow": ["bow", false]}
	var k: Array = kits[what]
	var s := _soldier("res://src/base/Superhero_Male_FullBody.gltf", "res://src/outfits/Male_Peasant.gltf", k[0], k[1])
	_pose(s[1], "Idle", 0.0)
	await process_frame
	_where(s[0])
	var poses := [["Idle", 0.0], ["Sword_Attack", 0.35], ["Sword_Block", 0.3], ["Pistol_Aim_Neutral", 0.2]]
	for a0 in OS.get_cmdline_user_args():
		if a0.begins_with("--poses="): # --poses=Jog_Fwd:0.1,Walk:0.4
			poses = []
			for one in a0.trim_prefix("--poses=").split(","):
				poses.append([one.split(":")[0], float(one.split(":")[1])])
	if OS.get_cmdline_user_args().has("--profile"):
		_profile = true
	var sheet := Image.create(PX * poses.size(), PX * 2, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.35, 0.45, 0.3, 1))
	for i in poses.size():
		_pose(s[1], poses[i][0], poses[i][1])
		for row in 2:
			var img: Image = await _shot(row == 0)
			img.convert(Image.FORMAT_RGBA8)
			sheet.blend_rect(img, Rect2i(0, 0, PX, PX), Vector2i(i * PX, row * PX))
	sheet.save_png("/tmp/preview_%s.png" % what)
	print("saved ", what)


func _where(n: Node) -> void:
	if n is MeshInstance3D and not (n.get_parent() is Skeleton3D):
		print(n.name, " at ", (n as Node3D).global_position, " scale ", (n as Node3D).global_transform.basis.get_scale(), " visible ", (n as Node3D).is_visible_in_tree())
	for c in n.get_children():
		_where(c)


const HORSE_M := 2.4


## The bounds of every skinned mesh under n, in world space, as posed now.
func _box(n: Node) -> AABB:
	var out := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var a: AABB = m.global_transform * m.get_aabb()
		out = a if first else out.merge(a)
		first = false
	return out


func _sizes(n: Node, d := 0) -> void:
	if n is MeshInstance3D:
		var a: AABB = (n as MeshInstance3D).get_aabb()
		print("  ".repeat(d), n.name, " aabb ", a.size, " global scale ", (n as Node3D).global_transform.basis.get_scale(), " at ", (n as Node3D).global_position)
	for c in n.get_children():
		_sizes(c, d + 1)


func _test() -> void:
	var s := _soldier("res://src/base/Superhero_Male_FullBody.gltf", "res://src/outfits/Male_Ranger.gltf", "res://src/items/Sword.fbx")
	_sizes(s[0])
	var sheet := Image.create(PX * 4, PX * 2, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.35, 0.45, 0.3, 1))
	var poses := [["Idle", 0.0], ["Walk", 0.3], ["Sword_Attack", 0.35], ["Death01", 2.0]]
	for i in poses.size():
		_pose(s[1], poses[i][0], poses[i][1])
		for row in 2:
			var img: Image = await _shot(row == 0)
			img.convert(Image.FORMAT_RGBA8)
			sheet.blend_rect(img, Rect2i(0, 0, PX, PX), Vector2i(i * PX, row * PX))
	sheet.save_png("/tmp/bake_test.png")
	print("saved")

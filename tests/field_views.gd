extends SceneTree
## Pictures of battlefields for checking them by eye: each kind of ground from above (as the
## battle draws it), and in 3D, true to scale, from a high and a low angle, and close up. Needs a screen (xvfb-run):
##   godot --rendering-driver opengl3 --script res://tests/field_views.gd -- --out=/tmp/views [--kinds=plain,forest+]

const SHOT := Vector2i(900, 550)
const KINDS := ["plain", "forest", "dunes", "scrub", "marsh", "steppe", "plain+", "forest+", "snow+"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var out: String = args.get("out", "/tmp/views")
	DirAccess.make_dir_recursive_absolute(out)
	var kinds: Array = Array(String(args["kinds"]).split(",")) if args.has("kinds") else KINDS
	for k in kinds:
		var t := BattleTerrain.make(String(k).trim_suffix("+"), String(k).ends_with("+"), Vector2(1800, 1100), 1234)
		var sheet := Image.create(SHOT.x * 2, SHOT.y * 2, false, Image.FORMAT_RGB8)
		var top: Image = await FieldScene.photo(t, root, SHOT.x)
		top.convert(Image.FORMAT_RGB8)
		sheet.blit_rect(top, Rect2i(Vector2i.ZERO, top.get_size()), Vector2i(0, 0))
		var views := [[45.0, 0.95], [15.0, 0.95], [20.0, 0.3]] # camera pitch (degrees), distance (field widths)
		for i in views.size():
			var img: Image = await _view(t, float(views[i][0]), float(views[i][1]))
			var at: Vector2i = [Vector2i(SHOT.x, 0), Vector2i(0, SHOT.y), Vector2i(SHOT.x, SHOT.y)][i]
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, SHOT), at)
		var s := t.summary()
		var path := "%s/field_%s.png" % [out, String(k).replace("+", "_hilly")]
		sheet.save_png(path)
		print("%s: %s (%.0f%% wooded, %.1f m from lowest to highest)" % [k, path, float(s["woods"]) * 100.0, s["relief"]])
	quit()


## The field in 3D (FieldScene), seen from the south at `pitch` degrees, from `far` field
## widths away (looking at its middle).
func _view(t: BattleTerrain, pitch: float, far: float) -> Image:
	var vp := SubViewport.new()
	vp.size = SHOT
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.own_world_3d = true
	root.add_child(vp)
	var scene := FieldScene.build(t)
	vp.add_child(scene)
	var cam := Camera3D.new()
	cam.fov = 50.0
	cam.far = 5000.0
	var m := scene.size_m
	var centre := Vector3(m.x * 0.5, 0.0, m.y * 0.5)
	var a := deg_to_rad(pitch)
	var dist := m.x * far
	cam.position = centre + Vector3(0.0, sin(a) * dist, cos(a) * dist)
	vp.add_child(cam)
	cam.look_at(centre)
	cam.current = true
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	vp.queue_free()
	return img

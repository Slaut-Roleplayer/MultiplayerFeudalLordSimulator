extends SceneTree
## Pictures of besieged settlements for checking them by eye: each kind of defences (or those
## named) from straight above, from the attackers' side, and close in at the gate. Needs a
## screen (xvfb-run):
##   godot --rendering-driver opengl3 --script res://tests/siege_views.gd -- --out=/tmp/sieges [--kinds=ditch and palisade,wagon ring] [--people=4000] [--culture=torc] [--ground=plain]

const SHOT := Vector2i(900, 550)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var out: String = args.get("out", "/tmp/sieges")
	DirAccess.make_dir_recursive_absolute(out)
	var kinds: Array = Array(String(args["kinds"]).split(",")) if args.has("kinds") else (Sieges.rules()["kinds"] as Dictionary).keys().filter(func(k: String) -> bool: return not k.begins_with("_"))
	var r := RTSim.rules()
	var size := Vector2(float(r["field"][0]), float(r["field"][1]))
	for k in kinds:
		var t := BattleTerrain.make(args.get("ground", "plain"), false, size, 4321)
		var s := SiegeField.build(t, {"kind": k, "people": int(args.get("people", "4000")), "culture": args.get("culture", "torc"), "seed": 11, "ladders": 0, "ram": false}, size, float(r["start_apart"]))
		var sheet := Image.create(SHOT.x * 2, SHOT.y * 2, false, Image.FORMAT_RGB8)
		var span := maxf(s.radius * 2.6 + 80.0, 160.0)
		var gate: Vector2 = s.gates[0]["pos"] if not s.gates.is_empty() else s.centre - Vector2(s.radius, 0)
		var shots := [
			await _shot(t, Vector3(s.centre.x, 1500.0, s.centre.y), Vector3(s.centre.x, 0.0, s.centre.y + 0.01), span, true),
			await _shot(t, Vector3(s.centre.x - span * 1.1, span * 0.55, s.centre.y + span * 0.25), Vector3(s.centre.x, 0.0, s.centre.y), 0.0, false),
			await _shot(t, Vector3(gate.x - 55.0, 22.0 + t.height_at(gate), gate.y + 25.0), Vector3(gate.x + 5.0, t.height_at(gate) + 2.0, gate.y), 0.0, false),
			await _inside(t, s)]
		for i in 4:
			var img: Image = shots[i]
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, SHOT), [Vector2i(0, 0), Vector2i(SHOT.x, 0), Vector2i(0, SHOT.y), Vector2i(SHOT.x, SHOT.y)][i])
		var path := "%s/siege_%s.png" % [out, String(k).replace(" ", "_").replace(",", "")]
		sheet.save_png(path)
		print("%s: %s (radius %.0f m, %d buildings, %d gates, %d towers)" % [k, path, s.radius, s.buildings.size(), s.gates.size(), s.towers.size()])
	quit()


## From inside, at a stair or a ladder up the wall if there is one, else at the middle.
func _inside(t: BattleTerrain, s: SiegeField) -> Image:
	if s.stairs.is_empty():
		return await _shot(t, Vector3(s.centre.x + 15.0, t.height_at(s.centre) + 14.0, s.centre.y + 40.0), Vector3(s.centre.x - 30.0, t.height_at(s.centre) + 2.0, s.centre.y - 10.0), 0.0, false)
	var st: Dictionary = s.stairs[0]
	var foot: Vector2 = st["foot"]
	var top: Vector2 = st["top"]
	var back := (foot - top).normalized()
	var eye := foot + back * 14.0 + back.orthogonal() * 9.0
	return await _shot(t, Vector3(eye.x, t.height_at(foot) + 9.0, eye.y), Vector3(top.x, t.height_at(foot) + 3.0, top.y), 0.0, false)


func _shot(t: BattleTerrain, from: Vector3, at: Vector3, ortho: float, top: bool) -> Image:
	var vp := SubViewport.new()
	vp.size = SHOT
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.own_world_3d = true
	root.add_child(vp)
	vp.add_child(FieldScene.build(t))
	var cam := Camera3D.new()
	cam.far = 6000.0
	if top:
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = ortho * SHOT.y / SHOT.x
		cam.position = from
		cam.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	else:
		cam.fov = 55.0
		cam.position = from
	vp.add_child(cam)
	if not top:
		cam.look_at(at)
	cam.current = true
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	vp.queue_free()
	return img

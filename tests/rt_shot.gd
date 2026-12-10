extends SceneTree
## A screenshot of a battle between two commanders on the tournament's armies, at a moment
## (needs a screen: xvfb-run):
##   godot --rendering-driver opengl3 --script res://tests/rt_shot.gd -- --seed=1000 --v0=20 --v1=14 --field=plain --at=200 --zoom=4 --out=/tmp/x.png [--focus=fight]

const Armies := preload("res://tests/rt_armies.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var units := UnitDB.load_default()
	var w := WorldData.load_default()
	var sim := Armies.make(units, w, int(args.get("seed", "1000")), true, ["random", "random"], false, args.get("field", "plain"))
	sim.commanders = [RTCommanders.make(int(args.get("v0", "20"))), RTCommanders.make(int(args.get("v1", "14")))]
	var at := float(args.get("at", "200"))
	while sim.time < at and sim.state != "done":
		sim.step(1.0 / 30.0)
	root.size = Vector2i(1360, 840)
	var view := RTView.new()
	root.add_child(view)
	view.start(sim, Color(0.25, 0.45, 0.75), Color(0.75, 0.25, 0.2))
	view.paused = true
	view.deploying = false
	view.zoom = float(args.get("zoom", "4"))
	view.set_mode("map")
	# look where the most men are fighting
	var best := Vector2(sim.field * 0.5)
	var most := -1
	for m in sim.soldiers:
		if m.active() and m.target != null and m.pos.distance_to(m.target.pos) < 3.0:
			var n := 0
			for o in sim.soldiers:
				if o.active() and o.pos.distance_squared_to(m.pos) < 900.0:
					n += 1
			if n > most:
				most = n
				best = m.pos
	view.cam = best
	while not view._baked:
		await process_frame
	# and the sharp close-up of what is in view, if zoomed in enough for one
	for i in 3:
		await process_frame
	while view._close_busy:
		await process_frame
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args.get("out", "/tmp/rt_shot.png"))
	print("at %.0f s, %d men fighting near %s" % [sim.time, most, best])
	quit()

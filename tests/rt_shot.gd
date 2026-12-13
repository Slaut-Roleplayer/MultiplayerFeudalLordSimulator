extends SceneTree
## A screenshot of a battle between two commanders on the tournament's armies, at a moment
## (needs a screen: xvfb-run):
##   godot --rendering-driver opengl3 --script res://tests/rt_shot.gd -- --seed=1000 --v0=20 --v1=14 --field=plain --at=200 --zoom=4 --out=/tmp/x.png [--focus=fight]
##   ... --siege="ditch and palisade" [--ladders=8] [--ram] [--men=200] [--def=80] [--culture=torc]: an assault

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
	var sim: RTSim
	if args.has("siege"): # --siege=KIND: an assault on those defences (--ladders=N, --ram)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var me := Group.new()
		me.morale = 65.0
		units.raise_into(me, rng, "torc", "warband", int(args.get("men", "200")))
		var foe := Group.new()
		foe.kind = "garrison"
		foe.morale = 55.0
		units.raise_into(foe, rng, args.get("culture", "torc"), "garrison", int(args.get("def", "80")))
		me.pos = Vector2(1000, 1000)
		foe.pos = me.pos
		var b := RTBattle.new()
		b.setup(me, foe, units, w, rng)
		b.field_kind = args.get("field", "plain")
		b.siege = {"id": -1, "kind": args["siege"], "people": int(args.get("people", "4000")), "culture": args.get("culture", "torc"), "ladders": int(args.get("ladders", "8")), "ram": args.has("ram"), "seed": 3}
		sim = b.clash({})
		sim.commanders[0] = RTCommanders.make(int(args.get("v0", "1")))
	else:
		sim = Armies.make(units, w, int(args.get("seed", "1000")), true, ["random", "random"], false, args.get("field", "plain"))
		sim.commanders = [RTCommanders.make(int(args.get("v0", "20"))), RTCommanders.make(int(args.get("v1", "14")))]
	var at := float(args.get("at", "200"))
	var n_step := 0
	while sim.time < at and sim.state != "done":
		sim.step(1.0 / 30.0)
		n_step += 1
		if args.has("until_fight") and n_step % 30 == 0: # --until_fight=N: stop once N men trade blows
			var close := 0
			for m in sim.soldiers:
				if m.active() and m.target != null and m.pos.distance_to(m.target.pos) < 3.0:
					close += 1
			if close >= int(args["until_fight"]):
				for i in int(args.get("then", "0")) * 30:
					sim.step(1.0 / 30.0)
				break
	var woods_at := Vector2(-1, -1)
	if args.has("woods"): # --woods: some men stood across the edge of a wood, to see the trees
		var y := sim.field.y * 0.5
		for yi in 40:
			var yy := sim.field.y * (0.2 + 0.015 * yi)
			for xi in range(int(sim.field.x * 0.2), int(sim.field.x * 0.8), 4):
				if not sim.ground.wooded(Vector2(xi, yy)) and sim.ground.wooded(Vector2(xi + 4, yy)):
					woods_at = Vector2(xi + 2, yy)
					break
			if woods_at.x >= 0.0:
				break
		var k := 0
		for m in sim.soldiers:
			if m.active() and k < 24:
				m.pos = woods_at + Vector2(-18.0 + (k % 12) * 3.0, -4.0 + (k / 12) * 6.0)
				m.vel = Vector2.ZERO
				k += 1
	if args.has("duel"): # --duel: the hero (one of our footmen, if there is none) next to an enemy rider, in the combat view
		if sim.hero == null:
			for m in sim.soldiers:
				if m.side == 0 and m.active() and not m.mounted and m.weapon == "melee":
					sim.hero = m
					break
		var foe: RTSoldier = null
		for m in sim.soldiers:
			if m.side == 1 and m.active() and m.mounted:
				foe = m
				break
		if foe != null:
			foe.heading = Vector2.DOWN
			foe.vel = Vector2.ZERO
			sim.hero.pos = foe.pos + Vector2(-2.6, -0.6)
			sim.hero.facing = (foe.pos - sim.hero.pos).normalized()
			sim.hero_aim = foe.pos
			woods_at = sim.hero.pos
			if args.has("unarmed"): # --unarmed: his fists, caught mid-punch
				sim.hero.weapon = "unarmed"
				sim.hero.shield = false
				sim.hero.struck_at = sim.time - 0.3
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
	if most < 0 or args.has("group"): # nobody at blows yet (or --group=infantry): the thickest crowd
		most = -1
		for m in sim.soldiers:
			if m.active() and (not args.has("group") or m.group == args["group"]):
				var n := 0
				for o in sim.soldiers:
					if o.active() and o.pos.distance_squared_to(m.pos) < 400.0:
						n += 1
				if n > most:
					most = n
					best = m.pos
	view.cam = best if woods_at.x < 0.0 else woods_at
	if args.has("duel"):
		view.set_mode("combat")
		view.zoom = float(args.get("zoom", "4"))
		view.cam = woods_at
		view.view_rot = float(args.get("turn", "0"))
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

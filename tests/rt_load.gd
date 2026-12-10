extends SceneTree
## How many men on the field before a step costs too much (not part of the quick tests).
##   godot --headless --script res://tests/rt_load.gd
## A frame at 60 fps has 16.7 ms; the battle steps 30 times a second, so a step should stay
## well under ~8 ms to leave room for drawing.


func _init() -> void:
	var w := WorldData.load_default()
	var units := UnitDB.load_default()
	for cap in [150, 300, 500, 800]:
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		var a := Group.new()
		a.morale = 60.0
		units.raise_into(a, rng, "torc", "warband", cap)
		var b := Group.new()
		b.morale = 60.0
		units.raise_into(b, rng, "torc", "garrison", cap)
		a.pos = Vector2(1000, 1000)
		b.pos = a.pos
		var sim := RTSim.new()
		sim.r = RTSim.rules().duplicate(true)
		RTSim._rules["max_on_field"] = cap
		sim.setup(a, b, units, w, rng, null)
		sim.commanders = [RTCommanders.make(20), RTCommanders.make(17)]
		sim.profiling = true
		var worst := 0.0
		var total := 0.0
		var steps := 0
		var t_fight := 0.0
		for i in 30 * 400:
			var t := Time.get_ticks_usec()
			sim.step(1.0 / 30.0)
			var ms := (Time.get_ticks_usec() - t) / 1000.0
			if sim.time > 15.0: # after the first moments
				total += ms
				steps += 1
				worst = maxf(worst, ms)
			if sim.state == "done":
				break
		print("cap %4d: %d men on the field at the start; %.1f ms a step on average, worst %.1f; worst by part %s" % [cap, sim.soldiers.size(), total / maxf(1, steps), worst, sim.profile])
	quit()

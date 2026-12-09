extends SceneTree
## Commanders fight one another with large random armies (not part of the quick tests: slow).
##   godot --headless --script res://tests/rt_tournament.gd -- --seeds=4 --versions=1,2,3 [--same]
## Each match is fought twice with the armies swapped, so neither side's luck decides it.

const TEMPLATES := ["levy", "militia", "warband", "garrison", "caravan_guard", "peasants"]

var _same := false # --same: both armies alike, so only the commanders differ


func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var seeds := int(args.get("seeds", "4"))
	_same = args.has("same")
	var versions: Array = []
	for v in String(args.get("versions", "1,2,3")).split(","):
		versions.append(int(v))
	var w := WorldData.load_default()
	var units := UnitDB.load_default()
	var score := {}
	var killed := {}
	for v in versions:
		score[v] = 0.0
		killed[v] = [0, 0]
	var t0 := Time.get_ticks_msec()
	for i in versions.size():
		for j in range(i + 1, versions.size()):
			var a: int = versions[i]
			var b: int = versions[j]
			for sd in seeds:
				for swap in 2:
					var rep := _battle(units, w, 1000 + sd, a if swap == 0 else b, b if swap == 0 else a)
					var win: int = rep["winner"]
					var va: int = a if swap == 0 else b
					var vb: int = b if swap == 0 else a
					if win == 0:
						score[va] += 1.0
					elif win == 1:
						score[vb] += 1.0
					else:
						score[va] += 0.5
						score[vb] += 0.5
					killed[va][0] += int(rep["lost"][1])
					killed[va][1] += int(rep["lost"][0])
					killed[vb][0] += int(rep["lost"][0])
					killed[vb][1] += int(rep["lost"][1])
					print("v%d (side 0) vs v%d (side 1), armies %d: %s wins; lost %s, %.0f s of battle  [%.0f s so far]" % [va, vb, 1000 + sd,
						("v%d" % va) if win == 0 else (("v%d" % vb) if win == 1 else "nobody"), rep["lost"], rep["time"], (Time.get_ticks_msec() - t0) / 1000.0])
	for v in versions:
		print("commander v%d: %.1f wins; killed %d, lost %d" % [v, score[v], killed[v][0], killed[v][1]])
	quit()


## Two random armies of the same size but random make-up (from a seed, so a swap gets the
## same two), each led by a version.
func _battle(units: UnitDB, w: WorldData, seed: int, v0: int, v1: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var cultures := units.cultures()
	var groups := []
	var size := rng.randi_range(300, 1500) # both armies the same size; what they are made of differs
	var plan := []
	for s in 2:
		var culture: String = cultures[rng.randi() % cultures.size()]
		var parts := []
		for p in rng.randi_range(1, 3):
			parts.append(TEMPLATES[rng.randi() % TEMPLATES.size()])
		plan.append({"culture": culture, "parts": parts, "morale": rng.randf_range(35.0, 70.0), "seed": rng.randi()})
	if _same:
		plan[1] = plan[0] # mirror armies: only the commanders differ
	for s in 2:
		var g := Group.new()
		g.name = "Army %d" % s
		g.morale = plan[s]["morale"]
		var r2 := RandomNumberGenerator.new()
		r2.seed = plan[s]["seed"]
		for p in plan[s]["parts"]:
			units.raise_into(g, r2, plan[s]["culture"], p, size / plan[s]["parts"].size())
		groups.append(g)
	var sim := RTSim.new()
	groups[0].pos = Vector2(1000, 1000)
	groups[1].pos = groups[0].pos
	sim.setup(groups[0], groups[1], units, w, rng, null)
	sim.commanders = [RTCommanders.make(v0), RTCommanders.make(v1)]
	for i in 30 * 900:
		sim.step(1.0 / 30.0)
		if sim.state == "done":
			break
	var rep := sim.report.duplicate()
	rep["time"] = sim.time
	if sim.state != "done":
		rep = {"winner": -1, "lost": sim.lost, "time": sim.time}
	return rep

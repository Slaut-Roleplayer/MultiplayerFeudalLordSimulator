extends SceneTree
## Generals of one kind of army against generals of another (not part of the quick tests: slow).
##   godot --headless --script res://tests/rt_versus.gd -- --a=15,13,1 --b=1,9,13,14 --army_a=horde [--army_b=random] [--seeds=4]
## Every A version leads army A against every B version leading army B, on each seed's
## armies (tests/rt_armies.gd, the same size), once from each side of the field; each army
## stays with its general. Prints how often each A version wins.

const Armies := preload("res://tests/rt_armies.gd")


func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var seeds := int(args.get("seeds", "4"))
	var va: Array = Array(String(args.get("a", "15,13")).split(",")).map(func(x: String) -> int: return int(x))
	var vb: Array = Array(String(args.get("b", "1,13")).split(",")).map(func(x: String) -> int: return int(x))
	var kind_a: String = args.get("army_a", "horde")
	var kind_b: String = args.get("army_b", "random")
	var units := UnitDB.load_default()
	var w := WorldData.load_default()
	var t0 := Time.get_ticks_msec()
	var total := {}
	for a in va:
		total[a] = [0.0, 0]
		for b in vb:
			var wins := 0.0
			for sd in seeds:
				for a_side in 2:
					var sim := Armies.make(units, w, 2000 + sd, false, [kind_a, kind_b], a_side == 1, Armies.FIELDS[sd % Armies.FIELDS.size()])
					sim.commanders = [RTCommanders.make(a), RTCommanders.make(b)] if a_side == 0 else [RTCommanders.make(b), RTCommanders.make(a)]
					for i in 30 * 1800:
						sim.step(1.0 / 30.0)
						if sim.state == "done":
							break
					var win: int = sim.report.get("winner", -1) if sim.state == "done" else -1
					var w_a := 1.0 if win == a_side else (0.5 if win == -1 else 0.0)
					wins += w_a
					print("v%d (%s) vs v%d (%s), armies %d on %s, A on side %d: %s; lost %s, %.0f s  [%.0f s so far]" % [a, kind_a, b, kind_b, 2000 + sd,
						sim.terrain.get("name", ""), a_side, "A wins" if w_a == 1.0 else ("draw" if w_a == 0.5 else "B wins"), sim.lost, sim.time, (Time.get_ticks_msec() - t0) / 1000.0])
			print("== v%d with a %s army against v%d with a %s army: %.1f of %d" % [a, kind_a, b, kind_b, wins, seeds * 2])
			total[a][0] += wins
			total[a][1] += seeds * 2
	for a in va:
		print("TOTAL v%d with a %s army: %.1f of %d" % [a, kind_a, total[a][0], total[a][1]])
	quit()

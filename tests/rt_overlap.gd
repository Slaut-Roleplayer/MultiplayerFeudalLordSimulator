extends SceneTree
## How much the living overlap during a battle: every 10 s, the pairs whose boxes (RTSim's
## bodies) overlap by more than 0.1 m, and the worst overlap.
##   godot --headless --script res://tests/rt_overlap.gd -- --seed=1000 [--until=300]

const Armies := preload("res://tests/rt_armies.gd")


func _initialize() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var units := UnitDB.load_default()
	var w := WorldData.load_default()
	var sim := Armies.make(units, w, int(args.get("seed", "1000")), true, ["random", "random"], false, "plain")
	sim.commanders = [RTCommanders.make(20), RTCommanders.make(14)]
	var until := float(args.get("until", "300"))
	var every := float(args.get("every", "10"))
	var next := every
	var worst_all := 0.0
	var pairs_all := 0
	while sim.time < until and sim.state != "done":
		sim.step(1.0 / 30.0)
		if sim.time >= next:
			next += every
			var o := overlaps(sim)
			worst_all = maxf(worst_all, o[1])
			pairs_all += o[0]
			print("%4d s  %3d pairs  worst %.2f m  (%d men up)" % [int(sim.time), o[0], o[1], o[2]])
	print("TOTAL %d pairs, worst %.2f m" % [pairs_all, worst_all])
	quit()


static func overlaps(sim: RTSim) -> Array:
	var men: Array[RTSoldier] = []
	for m in sim.soldiers:
		if m.active():
			men.append(m)
	var n := 0
	var worst := 0.0
	for i in men.size():
		for j in range(i + 1, men.size()):
			var a := men[i]
			var b := men[j]
			if a.pos.distance_squared_to(b.pos) > 9.0:
				continue
			var d := RTSim._box_push(a.pos - b.pos, RTSim.body_dir(a), sim.half_box(a), RTSim.body_dir(b), sim.half_box(b)).length()
			if d > 0.1:
				n += 1
				worst = maxf(worst, d)
				if OS.get_cmdline_user_args().has("--kinds") or (OS.get_cmdline_user_args().has("--bad") and d > 0.3):
					print("   %s/%s %.2f  %s %s  stun %.1f %.1f  fleeing %s %s  hero %s  v %.1f %.1f  %s %s" % ["H" if a.mounted else "F", "H" if b.mounted else "F", d, a.side, b.side, a.stun, b.stun, a.fleeing, b.fleeing, a == sim.hero or b == sim.hero, a.vel.length(), b.vel.length(), a.group, b.group])
	return [n, worst, men.size()]

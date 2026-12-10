extends SceneTree
## One battle between two commanders, told as it goes: every few seconds each group's men,
## order, formation and place, both sides' spirits; at the end who felled whom.
##   godot --headless --script res://tests/rt_trace.gd -- --seed=1000 --v0=4 --v1=1 [--same] [--every=10] [--kind=horde] [--kind1=random (side 1; default: as kind)] [--field=forest+]
## The armies are the tournament's (tests/rt_tournament.gd) for the same seed.

const Armies := preload("res://tests/rt_armies.gd")


func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var units := UnitDB.load_default()
	var w := WorldData.load_default()
	var kind: String = args.get("kind", "random")
	var kind1: String = args.get("kind1", kind)
	var sd := int(args.get("seed", "1000"))
	var sim := Armies.make(units, w, sd, args.has("same"), [kind, kind1], false, args.get("field", Armies.FIELDS[(sd - 1000) % Armies.FIELDS.size()]))
	sim.commanders = [RTCommanders.make(int(args.get("v0", "4"))), RTCommanders.make(int(args.get("v1", "1")))]
	var every := float(args.get("every", "10"))
	var next := 0.0
	for i in 30 * 1800:
		if sim.time >= next:
			next += every
			_snap(sim)
		sim.step(1.0 / 30.0)
		if sim.state == "done":
			break
	_snap(sim)
	print("on %s, winner: side %s; lost %s, %.0f s" % [sim.terrain.get("name", ""), sim.report.get("winner", -1), sim.lost, sim.time])
	var ks: Array = sim.kills.keys()
	ks.sort()
	for k in ks:
		print("  %-48s %d" % [k, sim.kills[k]])
	quit()


func _snap(sim: RTSim) -> void:
	print("t=%3.0f  morale %.0f / %.0f  lost %d / %d" % [sim.time, sim.morale[0], sim.morale[1], sim.lost[0], sim.lost[1]])
	for s in 2:
		for gr in RTSim.GROUPS:
			var gi: Dictionary = sim.group_info(s, gr)
			if int(gi["men"]) == 0:
				continue
			var o: Dictionary = sim.orders[s][gr]
			var near: Array = sim.nearest_enemy_to(s, gi["centre"])
			print("   %d %-15s %3d men  %-6s %-10s at (%4.0f,%4.0f)  nearest foe %4.0f (%s)  ammo %.2f" % [s, gr, gi["men"], o["order"], o["formation"],
				gi["centre"].x, gi["centre"].y, near[1], (near[0] as RTSoldier).group if near[0] != null else "-", gi["ammo"]])

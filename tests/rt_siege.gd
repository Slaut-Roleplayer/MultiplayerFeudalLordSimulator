extends SceneTree
## Assaults on each kind of defences (not part of the quick tests: slow), the attackers led by
## a commander version (default 1: everyone charges, archers shoot):
##   godot --headless --script res://tests/rt_siege.gd -- [--kinds=ditch and palisade,wagon ring] [--men=200] [--def=80] [--ladders=10] [--ram] [--v=1] [--seconds=900]

func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var units := UnitDB.load_default()
	var w := WorldData.load_default()
	var kinds: Array = Array(String(args["kinds"]).split(",")) if args.has("kinds") else (Sieges.rules()["kinds"] as Dictionary).keys().filter(func(k: String) -> bool: return not k.begins_with("_"))
	for k in kinds:
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var me := Group.new()
		me.name = "Attackers"
		me.morale = 60.0
		units.raise_into(me, rng, "torc", "warband", int(args.get("men", "200")))
		var foe := Group.new()
		foe.name = "Defenders"
		foe.kind = "garrison"
		foe.morale = 55.0
		units.raise_into(foe, rng, "torc", "garrison", int(args.get("def", "80")))
		me.pos = Vector2(1000, 1000)
		foe.pos = me.pos
		var b := RTBattle.new()
		b.setup(me, foe, units, w, rng)
		b.field_kind = "plain"
		b.siege = {"id": -1, "kind": k, "people": 3000, "culture": "torc", "ladders": int(args.get("ladders", "10")), "ram": args.has("ram"), "seed": 3}
		var t0 := Time.get_ticks_msec()
		b.field()
		var built := Time.get_ticks_msec() - t0
		var sim := b.clash({})
		sim.commanders[0] = RTCommanders.make(int(args.get("v", "1")))
		var s := sim.siege
		var most := float(args.get("seconds", "900"))
		var inside_at := -1.0
		while sim.state != "done" and sim.time < most:
			sim.step(1.0 / 15.0)
			if inside_at < 0.0:
				for m in sim._alive[0]:
					if s.depth(m.pos) >= 1 or m.up > 0.5:
						inside_at = sim.time
						break
		var opened := 0
		for g in s.gates:
			if g["open"]:
				opened += 1
		print("%-44s built in %d ms; %d buildings, %d gates (%d open), %d gaps, %d ladders up; first man in at %s; %s after %.0f s, lost %s" % [
			k, built, s.buildings.size(), s.gates.size(), opened, s.gaps.size() - opened, s.ladders.size(),
			"%.0f s" % inside_at if inside_at >= 0.0 else "never", ("attackers win" if sim.report.get("winner", -1) == 0 else ("defenders win" if sim.report.get("winner", -1) == 1 else "undecided")) if sim.state == "done" else "still fighting", sim.time, sim.lost])
	quit()

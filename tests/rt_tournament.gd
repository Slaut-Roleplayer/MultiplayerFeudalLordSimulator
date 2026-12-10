extends SceneTree
## Commanders fight one another with large random armies (not part of the quick tests: slow).
##   godot --headless --script res://tests/rt_tournament.gd -- --seeds=4 --versions=1,2,3 [--same] [--kind=horde] [--fields=plain,forest+ | --map] [--hz=15]
## Each match is fought twice with the armies swapped, so neither side's luck decides it.

const Armies := preload("res://tests/rt_armies.gd")

var _same := false # --same: both armies alike, so only the commanders differ
var _dt := 1.0 / 30.0 # --hz=15: fewer steps a second, for quicker runs
var _kind := "random" # --kind=horde: both armies riders' armies (tests/rt_armies.gd)
var _fields: Array = [] # kinds of field, one per seed in turn (--fields=plain,forest+; default all; --map: the map's)


func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var seeds := int(args.get("seeds", "4"))
	_same = args.has("same")
	_kind = args.get("kind", "random")
	_dt = 1.0 / float(args.get("hz", "30"))
	_fields = Array(String(args["fields"]).split(",")) if args.has("fields") else (Armies.FIELDS.duplicate() if not args.has("map") else [])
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
					print("v%d (side 0) vs v%d (side 1), armies %d on %s: %s wins; lost %s, %.0f s of battle  [%.0f s so far]" % [va, vb, 1000 + sd, rep["terrain"],
						("v%d" % va) if win == 0 else (("v%d" % vb) if win == 1 else "nobody"), rep["lost"], rep["time"], (Time.get_ticks_msec() - t0) / 1000.0])
	for v in versions:
		print("commander v%d: %.1f wins; killed %d, lost %d" % [v, score[v], killed[v][0], killed[v][1]])
	quit()


## A battle between two versions on the seed's armies.
func _battle(units: UnitDB, w: WorldData, seed: int, v0: int, v1: int) -> Dictionary:
	var field: String = _fields[(seed - 1000) % _fields.size()] if not _fields.is_empty() else ""
	var sim := Armies.make(units, w, seed, _same, [_kind, _kind], false, field)
	sim.commanders = [RTCommanders.make(v0), RTCommanders.make(v1)]
	for i in int(1800.0 / _dt):
		sim.step(_dt)
		if sim.state == "done":
			break
	var rep := sim.report.duplicate()
	if sim.state != "done":
		rep = {"winner": -1, "lost": sim.lost}
	rep["time"] = sim.time
	rep["terrain"] = sim.terrain.get("name", "")
	return rep

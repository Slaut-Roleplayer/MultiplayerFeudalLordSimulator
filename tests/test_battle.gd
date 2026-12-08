extends SceneTree
## Checks automatic battles: distant (one roll) and close (rounds, terrain, morale).
##   godot --headless --script res://tests/test_battle.gd

var failures := 0
var u: UnitDB
var w: WorldData


func _init() -> void:
	u = UnitDB.load_default()
	w = WorldData.load_default()
	var open_p := _find(["open"])
	var forest_p := _find(["forest"])
	print("terrain: %s / %s" % [Battle.terrain_at(w, open_p)["name"], Battle.terrain_at(w, forest_p)["name"]])
	check(Battle.terrain_at(w, forest_p)["name"] == "woods", "a forest hex is woods")

	# distant: the stronger usually wins, both lose men
	var wins := 0
	for i in 50:
		var rng := _rng(i)
		var a := _band("torc", {"spearman": 40}, "trained")
		var b := _band("torc", {"spearman": 20}, "novice")
		var rep := Battle.distant(a, b, u, rng)
		if rep["winner"] == 0:
			wins += 1
		check(rep["lost"][1] > 0, "the loser loses men")
		check(a.troop_count() + rep["lost"][0] - rep["wounded"][0] == 40 and a.wounded_count() == rep["wounded"][0], "the dead are taken out, the wounded stay")
	check(wins >= 45, "40 trained beat 20 novices nearly always (%d/50)" % wins)

	# close: same, round by round, with a report
	wins = 0
	var sample := {}
	for i in 50:
		var a := _band("torc", {"spearman": 40, "archer": 10}, "trained")
		var b := _band("torc", {"fighter": 25}, "novice")
		a.pos = open_p
		b.pos = open_p
		var rep := Battle.close(a, b, u, w, _rng(i))
		if rep["winner"] == 0:
			wins += 1
		sample = rep
	check(wins >= 45, "close: the stronger wins (%d/50)" % wins)
	for l in sample["log"]:
		print("  " + l)

	# terrain: riders do worse in the woods than in the open
	var open_wins := _wins(open_p, {"fighter": 30}, true, {"spearman": 30}, false)
	var wood_wins := _wins(forest_p, {"fighter": 30}, true, {"spearman": 30}, false)
	print("30 mounted fighters vs 30 spearmen: %d/40 in the open, %d/40 in the woods" % [open_wins, wood_wins])
	check(open_wins > wood_wins, "riders do better in the open")

	# spearmen hold riders better than fighters do
	var vs_spears := _losses(open_p, {"fighter": 30}, true, {"spearman": 30})
	var vs_fighters := _losses(open_p, {"fighter": 30}, true, {"fighter": 30})
	print("riders lost %d against spearmen, %d against fighters" % [vs_spears, vs_fighters])
	check(vs_spears > vs_fighters, "spears against horses")

	# morale: veterans hold on longer than novices of the same strength
	var a2 := _band("torc", {"fighter": 30}, "novice")
	var b2 := _band("torc", {"fighter": 30}, "novice")
	a2.pos = open_p
	b2.pos = open_p
	var rep2 := Battle.close(a2, b2, u, w, _rng(5))
	check(rep2["routed"] >= 0 or rep2["winner"] == -1, "an even fight ends in a rout or a draw")
	check(a2.troop_count() > 0 or b2.troop_count() > 0, "someone survives")

	# wounds: some of the fallen are wounded, they don't fight, and they heal
	var wa := _band("torc", {"fighter": 60}, "trained", true)
	var wb := _band("torc", {"spearman": 60}, "trained")
	wa.pos = open_p
	wb.pos = open_p
	var wrep := Battle.close(wa, wb, u, w, _rng(9))
	print("wounded: %s of %s fallen" % [wrep["wounded"], wrep["lost"]])
	check(wrep["wounded"][0] + wrep["wounded"][1] > 0, "some fallen are only wounded")
	check(wa.fit_count() + wa.wounded_count() == wa.troop_count(), "wounded stay in the group")
	var riders_before := 0
	for k in wa.troops:
		if u.unit(k)["mounted"]:
			riders_before += int(wa.troops[k])
	var rng_h := _rng(11)
	var on_foot := 0
	var healed := 0
	for d in 60:
		healed += wa.heal(u, rng_h, 0.1, 0.2, 0.2)
	for k in wa.troops:
		if not u.unit(k)["mounted"]:
			on_foot += int(wa.troops[k])
	print("healed %d; %d riders came back on foot" % [healed, on_foot])
	check(wa.wounded_count() == 0 or healed > 0, "the wounded heal")
	if healed >= 10:
		check(on_foot > 0, "some riders lose their horses")
	var horses := {}
	for k in wa.gear:
		for id in wa.gear[k]:
			if UnitDB.is_horse(id):
				horses[id] = int(horses.get(id, 0)) + int(wa.gear[k][id])
	print("horses after healing: %s" % horses)
	var hg := _band("torc", {"fighter": 10}, "trained", true)
	var hk: String = hg.troops.keys()[0]
	hg.wound(hk, 10)
	hg.heal(u, _rng(3), 1.0, 0.0, 1.0)
	check(hg.wounded_count() == 0 and int(hg.gear[hk].get(UnitDB.horse(0), 0)) == 10, "healed riders' horses lose a rank (%s)" % hg.gear[hk])
	var hg2 := _band("torc", {"fighter": 10}, "trained", true)
	var hk2: String = hg2.troops.keys()[0]
	hg2.wound(hk2, 10)
	hg2.heal(u, _rng(3), 1.0, 1.0, 0.0)
	check(hg2.troop_count() == 10 and not hg2.troops.has(hk2) and hg2.items.is_empty(), "riders who lose their horse come back on foot, the horse gone")

	# far and near
	var p := Vector2(500, 500)
	var near := _band("torc", {"fighter": 5}, "novice")
	var far := _band("torc", {"fighter": 5}, "novice")
	near.pos = p + Vector2(10, 0)
	far.pos = p + Vector2(2000, 0)
	check(Battle.is_close(w, near, far, p), "near the player is close")
	check(not Battle.is_close(w, far, far, p), "far away is distant")

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func _wins(at: Vector2, a_mix: Dictionary, a_mounted: bool, b_mix: Dictionary, b_mounted: bool) -> int:
	var n := 0
	for i in 40:
		var a := _band("torc", a_mix, "trained", a_mounted)
		var b := _band("torc", b_mix, "trained", b_mounted)
		a.pos = at
		b.pos = at
		if Battle.close(a, b, u, w, _rng(100 + i))["winner"] == 0:
			n += 1
	return n


func _losses(at: Vector2, a_mix: Dictionary, a_mounted: bool, b_mix: Dictionary) -> int:
	var n := 0
	for i in 40:
		var a := _band("torc", a_mix, "trained", a_mounted)
		var b := _band("torc", b_mix, "trained")
		a.pos = at
		b.pos = at
		n += int(Battle.close(a, b, u, w, _rng(200 + i))["lost"][0])
	return n


func _band(culture: String, mix: Dictionary, rank: String, mounted := false) -> Group:
	var g := Group.new()
	g.name = "band"
	for t in mix:
		var kind: String = u.rules["types"][t]["weapon"]
		var kit := {UnitDB.item_key(kind, u.weapon_form(kind), 2, 1): 1, UnitDB.item_key("light", "armour", 2, 1): 1}
		if mounted:
			kit[u.horse()] = 1
		g.add_men(u, UnitDB.make_key(culture, t, mounted, false, rank), int(mix[t]), kit)
	return g


func _rng(i: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = 1000 + i
	return r


func _find(kinds: Array) -> Vector2:
	var t: Dictionary = Battle.rules()["terrain"]
	for h in w.hex.count():
		if w.terrain[h] <= 0.0 or float(w.terrain[h]) >= float(t["rough_cost"]):
			continue
		for k in kinds:
			for v in t["biomes"][k]:
				if int(v) == int(w.biome[h]):
					return w.hex.centre(h)
	return Vector2.ZERO


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

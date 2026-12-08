extends SceneTree
## Prisoners: the beaten side's wounded can be taken captive, and sold as slaves in villages.
##   godot --headless --script res://tests/test_prisoners.gd

var failures := 0


func _init() -> void:
	var w := WorldData.load_default()
	var sim := WorldSim.new()
	sim.setup(w)
	var u := sim.units
	var at := w.hex.centre(w.settlement_hex[67])
	var me := Group.new()
	me.name = "us"
	me.cargo = sim.db.zeros()
	me.basis = sim.db.zeros()
	u.raise_into(me, sim.rng, "torc", "warband", 60)
	var them := Group.new()
	them.name = "them"
	them.cargo = sim.db.zeros()
	them.basis = sim.db.zeros()
	u.raise_into(them, sim.rng, "irami", "militia", 30)
	sim.groups.append(them)
	me.pos = at
	them.pos = at
	var rep := Battle.close(me, them, u, w, sim.rng)
	rep = sim.finish_battle(me, them, rep, true)
	print("battle: winner %d, lost %s, wounded %s" % [rep["winner"], rep["lost"], rep["wounded"]])
	check(rep["winner"] == 0, "60 warriors beat 30 militia")
	var caps: Dictionary = rep["loot"]["prisoners"]
	var n := 0
	for k in caps:
		n += int(caps[k])
	check(n == mini(rep["wounded"][1], them.wounded_count()) , "their wounded are offered as prisoners (%d)" % n)
	var before := them.troop_count()
	var got := sim.take_loot(me, them, {"prisoners": caps})
	var took := 0
	for k in got["prisoners"]:
		took += int(got["prisoners"][k])
	check(took == mini(n, me.prisoner_limit()), "taken up to the limit (%d of %d, limit %d)" % [took, n, me.prisoner_limit()])
	check(me.prisoner_count() == took and them.troop_count() == before - took, "they leave their side and join ours as prisoners")

	# selling: villages buy, towns don't
	var village := -1
	for s in w.settlements:
		if s["role"] == "village":
			village = s["id"]
			break
	var mv := sim.merchants_of(village)
	var mt := sim.merchants_of(67)
	check(mv.buys_slaves() and not mt.buys_slaves(), "villages buy slaves, towns don't")
	var p0 := mv.slave_price()
	var gold := me.gold
	var sold := mv.sell_prisoners(me, 3)
	print("sold %d at about %d each; next price %d" % [sold, p0, mv.slave_price()])
	check(sold == mini(3, took) and me.gold > gold, "prisoners sell for silver")
	check(mv.slave_price() <= p0, "the price falls as the village fills up")
	check(not mv.sells_good(sim.db.index["slaves"]) and not mv.buys_good(sim.db.index["slaves"]), "slaves aren't in the goods list")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

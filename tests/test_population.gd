extends SceneTree
## Populations: growth within 75-150% of the reference, village militias of a sixth of the
## people, losses from violence, abandoned villages, refugees, settlers and new villages;
## soldiers learn only in battle.
##   godot --headless --script res://tests/test_population.gd

var failures := 0


func _init() -> void:
	var w := WorldData.load_default()
	var sim := WorldSim.new()
	sim.setup(w)
	var vil: Market = null
	for m in sim.markets:
		if m.role == "village" and m.people > 1200 and m.people < 5000:
			vil = m
			break
	var militia: Group = sim.garrisons[vil.id]
	print("%s: %d people, militia %d" % [vil.settlement["name"], vil.people, militia.troop_count()])
	check(absi(militia.troop_count() - int(vil.people / 6.0)) <= 1, "a village's militia is a sixth of its people")

	# growth: back toward the reference, never past the natural bounds
	var low := sim.markets[(vil.slot + 1) % sim.markets.size()]
	low.set_people(low.ref_people * 0.8)
	var high := sim.markets[(vil.slot + 2) % sim.markets.size()]
	high.set_people(high.ref_people * 1.45)
	for d in 60:
		Population.day(sim)
	check(low.people > low.ref_people * 0.8 and low.people <= low.ref_people * 1.5, "a thin settlement grows back (%.2f)" % (low.people / low.ref_people))
	check(high.people < high.ref_people * 1.45 and high.people >= high.ref_people * 0.75, "a crowded one shrinks (%.2f)" % (high.people / high.ref_people))
	var before_g := low.consume[sim.db.index["grain"]]
	low.set_people(low.people * 1.2)
	check(low.consume[sim.db.index["grain"]] > before_g * 1.15, "more people eat more")

	# violence: dead militiamen are people lost; the militia refills from the people
	var p0 := vil.people
	militia.remove_men(sim.units, militia.troops.keys()[0], 50)
	Population.day(sim)
	check(vil.people < p0 - 40, "fallen militiamen are lost to the village (%d -> %d)" % [p0, vil.people])
	var me := Group.new()
	me.cargo = sim.db.zeros()
	me.basis = sim.db.zeros()
	var taken := Population.enslave(vil, me, 5)
	check(taken == 5 and me.prisoner_count() == 5, "villagers carried off as prisoners")
	var count0 := _live(sim)
	var ref_total := _ref(sim)
	var culture := vil.culture
	var groups0 := sim.groups.size()
	while not vil.ruined:
		Population.put_to_sword(vil)
		Population.day(sim)
	check(vil.ruined and vil.settlement.get("ruin", false) and not sim.garrisons.has(vil.id), "put to the sword again and again, the village is abandoned: a ruin")
	var refugees: Group = null
	var settlers: Group = null
	for g in sim.groups:
		if g.journey.get("kind", "") == "refugees":
			refugees = g
		if g.journey.get("kind", "") == "settlers":
			settlers = g
	check(refugees != null and refugees.people > 0, "its people leave as refugees")
	check(settlers != null and settlers.journey["culture"] != culture, "the player destroyed it: settlers of another people set out (%s)" % (settlers.journey["culture"] if settlers else "none"))
	check(sim.groups.size() == groups0 + 2, "refugees and settlers on the map")
	var settler_culture: String = settlers.journey["culture"]
	var dest: Market = sim.markets[int(refugees.journey["to"])]
	check(dest.culture == culture and dest.role == "village", "refugees head for a village of their people")
	var dest0 := dest.people
	for d in 120: # their march (only the moving: the whole world's days are slow to run)
		sim._move(6.0)
	check(not sim.groups.has(refugees) and dest.people > dest0, "refugees arrive and join it")
	check(not sim.groups.has(settlers), "settlers arrive")
	check(_live(sim) == count0, "as many settlements as before (%d / %d)" % [_live(sim), count0])
	var newest: Market = sim.markets[sim.markets.size() - 1]
	check(newest.role == "village" and newest.culture == settler_culture and sim.garrisons.has(newest.id), "a new village of the settlers' people, with a militia")
	check(absf(_ref(sim) - ref_total) < 1.0, "the world's reference population is unchanged")
	sim.advance(24.0)
	check(newest.stock[sim.db.index["grain"]] >= 0.0 and newest.people > 0, "the new village lives (%d people)" % newest.people)

	# an AI-destroyed village is replaced by one of the same people
	var v2: Market = null
	for m in sim.markets:
		if m.role == "village" and not m.ruined and m != newest:
			v2 = m
			break
	Population.abandon(sim, v2, false)
	var same := false
	for g in sim.groups:
		if g.journey.get("kind", "") == "settlers" and g.journey["culture"] == v2.culture:
			same = true
	check(same, "settlers of the same people replace a village lost to others")

	# soldiers learn only in battle
	var band := Group.new()
	sim.units.raise_into(band, sim.rng, "torc", "peasants", 10)
	sim.heal_day(band)
	check(band.troop_xp.is_empty() or band.troop_xp.values().max() == 0.0, "no experience from a day in camp")
	var foe := Group.new()
	sim.units.raise_into(foe, sim.rng, "torc", "peasants", 10)
	sim.battle_xp(band, foe, {"lost": [2, 6]})
	var xp := 0.0
	for k in band.troop_xp:
		xp += float(band.troop_xp[k])
	check(xp > 0.0, "experience from a battle")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func _live(sim: WorldSim) -> int:
	var n := 0
	for m in sim.markets:
		if not m.ruined:
			n += 1
	return n


func _ref(sim: WorldSim) -> float:
	var t := 0.0
	for m in sim.markets:
		if not m.ruined:
			t += m.ref_people
	return t


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

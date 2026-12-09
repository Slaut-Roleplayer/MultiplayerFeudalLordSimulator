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
	print("%s: %d people, garrison %d, levy %d" % [vil.settlement["name"], vil.people, militia.troop_count(), Population.levy_size(vil)])
	check(militia.troop_count() == 0, "a village keeps no soldiers in peace")
	check(Population.levy_size(vil) == int(vil.people / 10.0), "its levy is a tenth of its people")
	var town0: Market = null
	for m in sim.markets:
		if m.role == "town":
			town0 = m
			break
	var tg: Group = sim.garrisons[town0.id]
	check(tg.troop_count() == Population.garrison_size(town0) and tg.troop_count() > 0 and tg.troop_count() < town0.people / 50, "a town keeps a garrison of soldiers (%d for %d people)" % [tg.troop_count(), town0.people])

	# growth: a people thinned out grows back, a crowded one shrinks; the world's total counts too
	var thin := "irami"
	var crowd := "ulus"
	for m in sim.markets:
		if m.culture == thin:
			m.set_people(m.people * 0.7)
		elif m.culture == crowd:
			m.set_people(m.people * 1.4)
	var t0 := _total(sim, thin)
	var c0 := _total(sim, crowd)
	for d in 30:
		Population.day(sim)
	print("irami %.2f -> %.2f, ulus %.2f -> %.2f of reference" % [t0 / sim.ref_people[thin], _total(sim, thin) / sim.ref_people[thin], c0 / sim.ref_people[crowd], _total(sim, crowd) / sim.ref_people[crowd]])
	check(_total(sim, thin) > t0, "a thinned-out people grows back")
	check(_total(sim, crowd) < c0, "a crowded people shrinks")
	var low := sim.markets[(vil.slot + 1) % sim.markets.size()]
	var before_g := low.consume[sim.db.index["grain"]]
	low.set_people(low.people * 1.2)
	check(low.consume[sim.db.index["grain"]] > before_g * 1.15, "more people eat more")

	# war: the levy is called, fights, and goes home; the fallen are people lost
	var p0 := vil.people
	Population.call_levy(sim, vil)
	check(absi(militia.troop_count() - Population.levy_size(vil)) <= 3 and militia.morale < 40.0, "the levy is called, in low spirits")
	var club := false
	for k in militia.troops:
		for id in militia.gear.get(k, {}):
			if id.begins_with("melee/sword/0/0") or id.begins_with("light/armour/1/0"):
				club = true
	check(club, "with crude clubs and gambesons")
	militia.remove_men(sim.units, militia.troops.keys()[0], 50)
	Population.disband_levy(sim, vil)
	check(militia.troop_count() == 0 and absf(vil.people - (p0 - 50)) < 1.0, "the rest go home; the 50 fallen are lost to the village (%d -> %d)" % [p0, vil.people])

	# prosperity: it grows, ransacking takes silver and drops it, taxes follow it
	var pr := vil.prosperity
	var lord := sim.character(int(vil.settlement["lord"]))
	var inc := Lords.income(sim, lord)
	var silver := Population.ransack(vil)
	check(silver > 0.0 and vil.prosperity < pr - 20.0, "ransacking takes %d silver and prosperity (%d -> %d)" % [silver, pr, vil.prosperity])
	check(Lords.income(sim, lord) < inc, "and the lord's taxes fall")
	town0.prosperity = 100.0
	var hot := Population.disaster_chance(town0, 1.3) * 84.0
	var calm := sim.markets[town0.slot + 1]
	calm.prosperity = 50.0
	var cool := Population.disaster_chance(calm, 1.0) * 84.0
	print("disasters a year: prosperous and crowded %.2f, ordinary %.2f" % [hot, cool])
	Population.disaster(sim, calm, Population.rules()["disasters"]["list"][3])
	print(sim.news[-1])
	check(hot > cool * 4.0, "disasters strike the overly prosperous and crowded far more often")
	var me := Group.new()
	me.cargo = sim.db.zeros()
	me.basis = sim.db.zeros()
	var boss := Hero.new()
	boss.id = 777777
	me.heroes.append(boss)
	Hostile.act(sim, "enslave", vil, me, boss, true)
	check(me.slaves.size() == me.prisoner_limit(), "villagers carried off as slaves (%d)" % me.slaves.size())
	var genders := {}
	for s in me.slaves:
		genders[s["female"]] = true
	check(genders.size() == 2, "men and women")
	var count0 := _live(sim)
	var culture := vil.culture
	var groups0 := sim.groups.size()
	while not vil.ruined:
		Hostile.act(sim, "exterminate", vil, me, boss, true)
		Population.day(sim)
	check(vil.ruined and vil.settlement.get("ruin", false) and not sim.garrisons.has(vil.id), "put to the sword again and again, the village is abandoned under 50 people: a ruin")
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

	# a city can be put to the sword too
	var town: Market = null
	for m in sim.markets:
		if m.role == "town" and not m.ruined and m.people < 20000:
			town = m
			break
	var tp := town.people
	Hostile.act(sim, "exterminate", town, me, boss, true)
	check(town.people < tp * 0.75, "a town put to the sword")

	# where settlers go: free land, good ground, reachable, and no pattern
	var wd := sim.world
	var step := wd.hex.centre(0).distance_to(wd.hex.centre(wd.hex.neighbours(0)[0]))
	var sites := []
	var offsets := {}
	for m in sim.markets:
		if m.role != "town" or m.ruined or sites.size() >= 12:
			continue
		var p := Population.site_for(sim, m)
		if p == Vector2.INF:
			continue
		sites.append(p)
		var free := INF
		for o in sim.markets:
			free = minf(free, o.pos.distance_to(p) / step)
		var h := wd.hex_at(p)
		check(free >= 5.0, "a site on free land (%.1f hexes from the nearest settlement)" % free)
		check(wd.terrain[h] > 0.0 and wd.river[h] < 2 and wd.terrain[h] <= 6.0, "on good dry ground")
		check(wd.find_route(m.pos, p)["points"].size() >= 2, "reachable from the settlers' town")
		var off := (p - m.pos) / step
		offsets[Vector2i(roundi(off.x / 3.0), roundi(off.y / 3.0))] = true
	print("%d sites, %d distinct offsets from home" % [sites.size(), offsets.size()])
	check(sites.size() >= 8 and offsets.size() >= sites.size() - 2, "sites found, at no fixed offset from home")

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


func _total(sim: WorldSim, culture: String) -> float:
	var t := 0.0
	for m in sim.markets:
		if not m.ruined and m.culture == culture:
			t += m.people
	return t


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

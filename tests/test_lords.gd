extends SceneTree
## Lords: who holds what, families, income and hiring, war and the four hostile actions,
## lives that move on, heirs; bandits who prey on caravans and lords who hunt them.
##   godot --headless --script res://tests/test_lords.gd

var failures := 0


func _init() -> void:
	var w := WorldData.load_default()
	var sim := WorldSim.new()
	sim.setup(w)

	# every town and castle has a lord, who holds its villages too
	var lords := 0
	var all_held := true
	for m in sim.markets:
		var lord := sim.character(int(m.settlement.get("lord", 0)))
		if lord == null or not m.id in lord.holdings:
			all_held = false
		if m.role != "village":
			lords += 1
	check(all_held, "every settlement has a lord who holds it")
	check(sim.armies.size() == lords, "%d lords, one per town and castle, each with an army" % lords)

	var army: Group = sim.armies.values()[0]
	var lord := army.leader()
	var sib := Lords.siblings(sim, lord)
	print("%s, %d: father %s, mother %s, spouse %s, %d children, %d siblings, holds %d places" % [lord.name, lord.age,
		sim.character(lord.father).name, sim.character(lord.mother).name, sim.character(lord.spouse).name if lord.spouse else "none",
		lord.children.size(), sib.size(), lord.holdings.size()])
	check(sim.character(lord.father) != null and sim.character(lord.mother) != null, "a lord has parents (living or not)")
	var families := 0
	for a in sim.armies.values():
		var l: Hero = a.leader()
		if (l.spouse != 0 or not l.owned.is_empty()) and not l.children.is_empty():
			families += 1
	check(families > lords / 4, "many lords have a spouse or owned partners, and children (%d)" % families)

	# income and hiring
	check(Lords.income(sim, lord) > 0.0, "a lord has an income from his people (%.1f a day)" % Lords.income(sim, lord))
	var men := army.troop_count()
	army.gold = 100000.0
	Lords.day(sim)
	check(army.troop_count() > men or army.troop_count() >= army.size_limit(sim.db), "he hires men (%d -> %d)" % [men, army.troop_count()])

	# war: a full army marches on a weaker place, beats it and does one of the four things
	var village: Market = null
	for m in sim.markets:
		if m.role == "village" and not m.id in lord.holdings and m.people < 400 and not m.ruined:
			village = m
			break
	army.pos = village.pos + Vector2(3, 3)
	army.path = PackedVector2Array()
	army.plan = {}
	sim.units.raise_into(army, sim.rng, lord.culture, "warband", army.size_limit(sim.db))
	check(Lords.wants_war(sim, army), "a full army wants war")
	WarbandAI.think(sim, army, 1)
	check(army.plan.get("do", "") == "war", "it picks a target (%s)" % army.plan)
	var target := sim.market_of(int(army.plan["target"]))
	var before_holder := int(target.settlement["lord"])
	var gar: Group = sim.garrisons[target.id]
	check(army.strength(sim.units) > gar.strength(sim.units), "a weaker one")
	WarbandAI._assault(sim, army, target.id)
	print("news: %s" % sim.news)
	check(not sim.news.is_empty(), "the place is dealt with")

	var me := Group.new()
	me.cargo = sim.db.zeros()
	var boss := Hero.new()
	boss.id = 999999
	sim.add_character(boss)
	me.heroes.append(boss)
	var t := sim.market_of(int(sim.world.settlements[5]["id"]))
	var p0r := t.prosperity
	Hostile.act(sim, "ransack", t, me, boss, true)
	check(t.prosperity < p0r and me.gold > 0.0, "ransack takes silver and prosperity")
	var p0 := t.people
	Hostile.act(sim, "exterminate", t, me, boss, true)
	check(t.people < p0, "exterminate kills")
	Hostile.act(sim, "enslave", t, me, boss, true)
	check(not me.slaves.is_empty(), "enslave carries them off")
	var old := sim.character(int(t.settlement["lord"]))
	Hostile.act(sim, "conquer", t, me, boss, true)
	check(int(t.settlement["lord"]) == boss.id and t.id in boss.holdings and not t.id in old.holdings, "conquer: it changes hands")
	check(Lords.income(sim, boss) > 0.0, "and pays its new lord")

	# lives move on: a dead lord's heir takes his lands and his army
	var a2: Group = null
	for a in sim.armies.values():
		if Lords.claimants(sim, a.leader()).size() <= 1 and (a.leader() as Hero).alive:
			a2 = a
			break
	var l2 := a2.leader()
	var held := l2.holdings.duplicate()
	var heir := Lords.heir_of(sim, l2)
	Lords.die(sim, l2)
	var now := a2.leader()
	print("%s dies; %s (%s) takes over" % [l2.name, now.name, "heir" if heir == now else "kinsman"])
	check(not l2.alive and now != l2 and now.holdings == held and sim.armies.has(now.id), "the heir takes his lands and his army")
	var ages := lord.age
	var kids0 := 0
	for a in sim.armies.values():
		kids0 += (a.leader() as Hero).children.size()
	for y in 10:
		Lords.year(sim)
	var kids1 := 0
	for a in sim.armies.values():
		kids1 += (a.leader() as Hero).children.size()
	check(lord.age == ages + 10 or not lord.alive, "a year at a time, they age")
	check(kids1 > kids0, "children are born (%d -> %d)" % [kids0, kids1])

	# a lord with several children: his lands are shared, or fought over
	var shared := 0
	var wars := 0
	for a in sim.armies.values().duplicate():
		var l: Hero = a.leader()
		if not l.alive or l.holdings.size() < 3 or Lords.claimants(sim, l).size() < 2:
			continue
		var claim := Lords.claimants(sim, l)
		Lords.die(sim, l)
		var holders := 0
		for c in claim:
			if not c.holdings.is_empty():
				holders += 1
			if not c.rivals.is_empty():
				wars += 1
		check(holders >= 2, "the children share the lands (%d holders)" % holders)
		shared += 1
		if shared >= 8:
			break
	print("successions: %d, claimants at war: %d; %s" % [shared, wars, sim.news.slice(-3)])
	check(shared > 0, "successions with several children happened")

	# bandits: in the wilds, they fall on weaker caravans; lords hunt them
	var bands: Array[Group] = []
	for g in sim.groups:
		if g.kind == "bandits":
			bands.append(g)
	check(bands.size() > 10, "%d bandit bands" % bands.size())
	var band := bands[0]
	var car: Group = sim.caravans()[0]
	car.troops = {}
	car.gear = {}
	sim.units.raise_into(car, sim.rng, "torc", "peasants", 2)
	car.pos = band.pos + Vector2(4, 0)
	car.wait = 1000.0
	band.path = PackedVector2Array()
	band.plan = {}
	WarbandAI.think(sim, band, 1)
	check(band.plan.get("do", "") == "prey" and int(band.plan["target"]) == car.id, "bandits go for a weak caravan nearby")
	band.pos = car.pos
	var cg := car.gold
	WarbandAI.think(sim, band, 2)
	check(car.gold < cg or not sim.groups.has(car), "and rob it")

	var hunter: Group = sim.armies.values()[5]
	var hl := hunter.leader()
	var seat: Dictionary = sim.world.by_id[hl.holdings[0]]
	var b2 := bands[1]
	b2.pos = seat["pos"] + Vector2(20, 0)
	b2.troops = {}
	b2.gear = {}
	sim.units.raise_into(b2, sim.rng, "torc", "peasants", 1)
	hunter.troops = {}
	hunter.gear = {}
	sim.units.raise_into(hunter, sim.rng, hl.culture, "warband", int(hunter.size_limit(sim.db) * 0.3))
	hunter.pos = seat["pos"]
	hunter.path = PackedVector2Array()
	hunter.plan = {}
	WarbandAI.think(sim, hunter, 1)
	check(hunter.plan.get("do", "") == "hunt", "a lord hunts bandits near his lands (%s)" % hunter.plan)

	# the world runs with all of it
	var t0 := Time.get_ticks_msec()
	sim.advance(24.0 * 5)
	print("5 days with lords and bandits: %d ms; %d news, e.g. %s" % [Time.get_ticks_msec() - t0, sim.news.size(), sim.news.slice(0, 3)])
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

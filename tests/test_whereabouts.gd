extends SceneTree
## Every living character is always in exactly one group: a settlement's, a caravan, an
## army, a band. Owned people travel with their owner, eat and share the captives' room.
##   godot --headless --script res://tests/test_whereabouts.gd

var failures := 0


func _init() -> void:
	var w := WorldData.load_default()
	var sim := WorldSim.new()
	sim.setup(w)
	_check_all(sim, "at the start")

	# owned people go with their owner's army
	var owner_army: Group = null
	for a in sim.armies.values():
		if not (a.leader() as Hero).owned.is_empty():
			owner_army = a
			break
	var lord: Hero = owner_army.leader()
	var partners := 0
	for id in lord.owned:
		var o := sim.character(id)
		if o.partner:
			partners += 1
			check(o.group_id == owner_army.id, "owned partners travel with their owner")
		else:
			check(o.group_id != owner_army.id, "owned kin (daughters, sisters) stay at home")
	check(owner_army.owned_here() == partners, "the partners are counted there")
	check(Upkeep.mouths(owner_army) == owner_army.troop_count() + owner_army.heroes.size() + owner_army.household.size(), "they eat")
	check(owner_army.captive_room() == owner_army.prisoner_limit() - owner_army.owned_here(), "they take captives' room")
	var kin := sim.character(lord.father)
	if kin != null and kin.alive:
		check(sim.settlement_group(lord.holdings[0]).household.has(kin), "a lord's kin live at his seat")

	# time passes: births, deaths, successions, wars
	for y in 3:
		Lords.year(sim)
	for a in sim.armies.values().duplicate().slice(0, 40):
		if (a.leader() as Hero).alive:
			Lords.die(sim, a.leader())
	sim.advance(24.0 * 3)
	_check_all(sim, "after three years of lives and three days of the world")

	# a settlement abandoned: its people go with the refugees, then live where they arrive
	var v: Market = null
	for m in sim.markets:
		if not m.ruined and sim.settlement_group(m.id) != null and not sim.settlement_group(m.id).household.is_empty():
			v = m
			break
	if v != null:
		var someone: Hero = sim.settlement_group(v.id).household[0]
		Population.abandon(sim, v, false)
		_check_all(sim, "after a village is abandoned")
		for d in 200:
			sim._move(6.0)
		_check_all(sim, "after the refugees arrive")
		var at := sim.group_by_id(someone.group_id)
		check(at != null and at.kind == "garrison" and at.home != v.id, "%s lives in another settlement now" % someone.name)
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func _check_all(sim: WorldSim, when: String) -> void:
	var seen := {}
	var all: Array[Group] = []
	all.append_array(sim.groups)
	for g in sim.garrisons.values():
		all.append(g)
	for g in sim.armies.values():
		if not all.has(g):
			all.append(g)
	for g in all:
		for h in g.heroes + g.household:
			seen[h.id] = int(seen.get(h.id, 0)) + 1
			if h.group_id != g.id:
				failures += 1
				print("FAIL %s: %s is in %s but thinks it is in %d" % [when, h.name, g.name, h.group_id])
				return
	for id in sim.armies:
		var a: Group = sim.armies[id]
		if a.leader() == null or a.leader().id != id:
			failures += 1
			print("FAIL %s: the army of %d has lost its leader" % [when, id])
			return
	var lost := 0
	var twice := 0
	var living := 0
	for id in sim.characters:
		var h: Hero = sim.characters[id]
		if not h.alive:
			continue
		living += 1
		if not seen.has(id):
			lost += 1
		elif seen[id] > 1:
			twice += 1
	print("%s: %d living characters, %d nowhere, %d in two places" % [when, living, lost, twice])
	check(lost == 0 and twice == 0, "every living character is in exactly one group (%s)" % when)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

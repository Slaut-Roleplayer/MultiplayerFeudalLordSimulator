extends SceneTree
## Sieges: works built, stores eaten, hunger, yielding; lords besieging and relieving; every
## kind of defences laid out on the battle field, defenders on the walls, attackers finding
## their way in; the world's lords and outlaws moving on their own.
##   godot --headless --script res://tests/test_sieges.gd

var failures := 0


func _init() -> void:
	var w := WorldData.load_default()
	var sim := WorldSim.new()
	sim.setup(w)
	var player := Group.new()
	player.id = 1
	player.cargo = sim.db.zeros()
	player.basis = sim.db.zeros()
	var me := Hero.new()
	me.id = 1
	player.heroes.append(me)
	sim.units.raise_into(player, sim.rng, "torc", "warband", 60)
	sim.player_group = player

	# a walled place, besieged by the player
	var m: Market = null
	for x in sim.markets:
		if not x.ruined and Sieges.walled(x) and Sieges.serves(x, "ladder") and Sieges.serves(x, "ram") and sim.garrisons.has(x.id):
			m = x
			break
	check(m != null, "a walled settlement with a gate")
	player.pos = m.pos
	var s := Sieges.start(sim, m, player)
	var gar: Group = sim.garrisons[m.id]
	check(gar.levied > 0, "the levy is called behind the walls")
	for h in 24:
		Sieges.hour(sim)
	check(float(s["ladders"]) > 0.0, "ladders built while camped (%.1f)" % float(s["ladders"]))
	var want := Sieges.ladders_wanted(player)
	for h in 24 * 4:
		Sieges.hour(sim)
	check(float(s["ladders"]) >= want and float(s["ram"]) > 0.0, "ladders enough, then the ram (%.1f ladders, ram %.2f)" % [float(s["ladders"]), float(s["ram"])])
	check(Sieges.ready(sim, m.id, player) and Sieges.hold(sim, m.id, player) < float(Sieges.kind_of(m)["hold"]), "with the works, the walls count for less")
	# stores, hunger, yielding
	var levy := gar.levied
	sim.hours += 24.0
	var yielded := []
	for d in 200:
		Population.day(sim) # a besieged place keeps its levy
		yielded = Sieges.day(sim)
		if not yielded.is_empty():
			break
	check(gar.levied == levy or gar.levied > 0, "a besieged place keeps its levy overnight")
	check(m.id in yielded, "starved, it yields (%d days hungry)" % int(s["hungry"]))
	Sieges.yield_to(sim, m.id)
	check(gar.fit_count() == 0 and not sim.sieges.has(m.id), "the garrison lays down its arms")

	# a siege lifted when the besieger leaves
	var m2: Market = null
	for x in sim.markets:
		if x != m and not x.ruined and Sieges.walled(x) and sim.garrisons.has(x.id):
			m2 = x
			break
	player.pos = m2.pos
	Sieges.start(sim, m2, player)
	player.pos = m2.pos + Vector2(5000, 0)
	Sieges.hour(sim)
	check(not sim.sieges.has(m2.id), "marching off lifts the siege")

	# a lord besieges, and the place's own lord comes to relieve it
	var target: Market = null
	var att: Group = null
	var owner: Hero = null
	for id in sim.armies:
		var a: Group = sim.armies[id]
		for x in sim.markets:
			if x.ruined or not Sieges.walled(x) or int(x.settlement.get("lord", 0)) == a.leader().id or int(x.settlement.get("lord", 0)) == 0:
				continue
			if x.pos.distance_to(a.pos) < 30.0 * QuestLib.hex_px(sim):
				target = x
				att = a
				owner = sim.character(int(x.settlement["lord"]))
				break
		if target != null:
			break
	check(target != null, "a lord with a walled place in reach")
	if target != null:
		att.pos = target.pos
		att.plan = {"do": "war", "target": target.id}
		WarbandAI.on_arrival(sim, att)
		check(sim.sieges.has(target.id) and att.plan.get("do", "") == "siege", "a lord lays siege to walls rather than throw his men at them")
		var rel: Group = sim.armies.get(owner.id)
		if rel != null and sim.groups.has(rel) and owner.holdings.has(target.id):
			rel.path = PackedVector2Array()
			rel.plan = {}
			rel.pos = target.pos + Vector2(30, 0)
			for k in rel.troops.keys():
				rel.troops[k] = int(rel.troops[k]) * 5 # strong enough to try
			WarbandAI._lord_plan(sim, rel)
			check(rel.plan.get("do", "") == "relieve" and int(rel.plan["target"]) == att.id, "its own lord marches to break the siege")
		for d in 120:
			if not sim.sieges.has(target.id):
				break
			for h in 24:
				Sieges.hour(sim)
			WarbandAI._siege_day(sim, att, target.id)
			Sieges.day(sim)
		check(not sim.sieges.has(target.id) or Sieges.of(sim, target.id).get("yielded", false), "the siege ends: stormed, thrown back or starved (%s)" % str(sim.news.slice(maxi(0, sim.news.size() - 2))))

	# every kind of defences on the field
	var r := RTSim.rules()
	var size := Vector2(float(r["field"][0]), float(r["field"][1]))
	for k in (Sieges.rules()["kinds"] as Dictionary).keys():
		if k.begins_with("_"):
			continue
		var t := BattleTerrain.make("plain", false, size, 99)
		var sf := SiegeField.build(t, {"kind": k, "people": 3000, "culture": "irami", "seed": 5, "ladders": 6, "ram": true}, size, float(r["start_apart"]))
		var rings: int = (Sieges.rules()["kinds"][k]["rings"] as Array).size()
		var ok := sf.rings.size() == rings and (rings == 0 or sf.depth(sf.centre) >= 1 or sf.line) and not sf.blocked(sf.centre)
		var gates_ok := true
		for g in sf.gates:
			gates_ok = gates_ok and not sf.blocked(g["out"])
		check(ok and gates_ok, "%s: laid out (%d rings, %d gates, %d buildings, %d towers)" % [k, sf.rings.size(), sf.gates.size(), sf.buildings.size(), sf.towers.size()])

	# an assault: the defenders on their walls, the attackers working their way in
	var units := sim.units
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var a1 := Group.new()
	units.raise_into(a1, rng, "torc", "warband", 120)
	a1.morale = 60.0
	var d1 := Group.new()
	d1.kind = "garrison"
	units.raise_into(d1, rng, "torc", "garrison", 50)
	d1.morale = 60.0
	a1.pos = Vector2(1000, 1000)
	d1.pos = a1.pos
	var b := RTBattle.new()
	b.setup(a1, d1, units, w, rng)
	b.field_kind = "plain"
	b.siege = {"id": -1, "kind": "ditch and palisade", "people": 2000, "culture": "torc", "ladders": 6, "ram": false, "seed": 2}
	b.field()
	var rt := b.clash({})
	var up := 0
	var arch := 0
	for x in rt.soldiers:
		if x.side == 1 and x.group == "missile":
			arch += 1
			if x.up > 0.5:
				up += 1
	check(arch > 0 and up >= arch * 0.8, "the defenders' archers up on the walk (%d of %d)" % [up, arch])
	rt.commanders[0] = RTCommanders.make(1)
	var inside := false
	var walled_out := true
	while rt.time < 600.0 and rt.state != "done" and not inside:
		rt.step(1.0 / 15.0)
		for x in rt._alive[0]:
			if rt.siege.blocked(x.pos):
				walled_out = false
			if rt.siege.depth(x.pos) >= 1 or x.up > 0.5:
				inside = true
	check(walled_out, "no attacker walks through the palisade")
	check(inside or rt.state == "done", "they get in (ladders: %d up), or the fight ends first" % rt.siege.ladders.size())

	# the world moves: lords and outlaws think every hour
	var at := {}
	for g in sim.groups:
		if WarbandAI.is_warband(g):
			at[g.id] = g.pos
	sim.advance(24.0 * 3)
	var moved := 0
	for g in sim.groups:
		if at.has(g.id) and g.pos.distance_to(at[g.id]) > 1.0:
			moved += 1
	check(moved > 0, "lords and outlaws move on their own (%d of %d)" % [moved, at.size()])
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)
	else:
		print("ok: " + what)

class_name WarbandAI
extends RefCounted
## Lords' armies and bandit bands on the map (rules in data/lords/*.json, docs/lords.md).
##
## A lord's army: nearly full, it marches on the nearest weaker settlement not his own and,
## having beaten its defenders, conquers, ransacks, enslaves or exterminates it; otherwise it
## hunts weaker bandits near his lands; otherwise it goes home. Bandits roam near their lair
## in the wilds and fall on weaker caravans.
##
## g.plan: {"do": "war"|"hunt"|"prey"|"home"|"roam", "target": settlement id or group id}.

const BANDITS := "res://data/lords/bandits.json"
const REROUTE_HOURS := 3
const CHASE_HOURS := 48.0 # a chase given up after this long
const IDLE_HOURS := 12 # a lord with nothing to do thinks again this often

static var _bandit_rules := {}


static func bandit_rules() -> Dictionary:
	if _bandit_rules.is_empty():
		_bandit_rules = JSON.parse_string(FileAccess.get_file_as_string(BANDITS))
	return _bandit_rules


static func is_warband(g: Group) -> bool:
	return g.kind == "lord" or g.kind == "bandits"


static func _hex_px(sim: WorldSim) -> float:
	var w := sim.world
	return w.hex.centre(0).distance_to(w.hex.centre(w.hex.neighbours(0)[0]))


## Every hour, for every army and band.
static func think(sim: WorldSim, g: Group, hour: int) -> void:
	var plan := g.plan
	var chasing: String = plan.get("do", "")
	if chasing in ["hunt", "prey", "relieve"]:
		var prey := _group(sim, int(plan["target"])) if int(plan["target"]) != (sim.player_group.id if sim.player_group != null else -1) else sim.player_group
		if prey == null or sim.hours > float(plan.get("until", INF)):
			g.plan = {} # gone, or got away
		elif g.pos.distance_to(prey.pos) <= _meet(sim):
			if prey == sim.player_group:
				sim.player_attacked_by = g.id # the player chooses how to meet him (campaign map)
			else:
				_clash(sim, g, prey)
			g.plan = {}
		elif hour % REROUTE_HOURS == 0 or not g.is_moving():
			g.set_route(sim.world.find_route(g.pos, prey.pos))
		return
	if chasing == "siege":
		if hour == 12:
			_siege_day(sim, g, int(plan["target"]))
		return
	if g.is_moving():
		return
	if g.kind == "lord":
		# an idle lord looks about him every IDLE_HOURS (each at his own hour), not every hour
		if g.plan.is_empty() and (hour + g.id) % IDLE_HOURS != 0:
			return
		_lord_plan(sim, g)
	else:
		_bandit_plan(sim, g)


## Arrived where it was going.
static func on_arrival(sim: WorldSim, g: Group) -> void:
	match g.plan.get("do", ""):
		"war":
			var id := int(g.plan["target"])
			g.plan = {}
			if sim.slot_of.has(id) and Sieges.walled(sim.market_of(id)) and not sim.sieges.has(id):
				Sieges.start(sim, sim.market_of(id), g)
				g.plan = {"do": "siege", "target": id}
			else:
				_assault(sim, g, id)
		"home":
			g.plan = {}
			if not g.prisoners.is_empty() and sim.slot_of.has(g.home):
				sim.sell_captives(g, sim.slot_of[g.home])
		"roam":
			g.plan = {}


static func _meet(sim: WorldSim) -> float:
	return 0.7 * sim.world.hex.squash * sim.world.hex.unit


static func _group(sim: WorldSim, id: int) -> Group:
	for x in sim.groups:
		if x.id == id:
			return x
	return null


static func _go(sim: WorldSim, g: Group, to: Vector2, plan: Dictionary) -> bool:
	var r := sim.world.find_route(g.pos, to)
	if r["points"].size() < 2:
		return false
	g.set_route(r)
	g.plan = plan
	return true


# --- lords ---------------------------------------------------------------------------

static func _lord_plan(sim: WorldSim, g: Group) -> void:
	var lord := g.leader()
	var r := Lords.rules()
	var step := _hex_px(sim)
	var mine := g.strength(sim.units)
	# first his own: a holding of his under siege, if he is strong enough to break it
	var sr: Dictionary = Sieges.rules()["lords"]
	for hid in lord.holdings:
		if not sim.sieges.has(hid):
			continue
		var b := sim.group_by_id(int(sim.sieges[hid]["by"]))
		if b != null and b != g and b.pos.distance_to(g.pos) <= float(sr["relieve_hexes"]) * step and mine > b.strength(sim.units) * 1.1:
			if _go(sim, g, b.pos, {"do": "relieve", "target": b.id, "until": sim.hours + CHASE_HOURS * 2}):
				return
	# a civil war comes first: the nearest holding of a rival he is strong enough to take
	var rival_target: Market = null
	for rid in lord.rivals.duplicate():
		var rv := sim.character(rid)
		if rv == null or not rv.alive or rv.holdings.is_empty():
			lord.rivals.erase(rid) # that war is over
			continue
		for hid in rv.holdings:
			var m := sim.market_of(hid)
			if mine > Population.defence_strength(sim, m) * float(r["war"]["margin"]) and (rival_target == null or m.pos.distance_squared_to(g.pos) < rival_target.pos.distance_squared_to(g.pos)):
				rival_target = m
	if rival_target != null and _go(sim, g, rival_target.pos, {"do": "war", "target": rival_target.id}):
		return
	if Lords.wants_war(sim, g):
		var best: Market = null
		var reach := float(r["war"]["range_hexes"]) * step
		for m in sim.markets:
			if m.ruined or m.id in lord.holdings or m.pos.distance_to(g.pos) > reach:
				continue
			var theirs := Population.defence_strength(sim, m)
			if mine > theirs * float(r["war"]["margin"]) and (best == null or m.pos.distance_squared_to(g.pos) < best.pos.distance_squared_to(g.pos)):
				best = m
		if best != null and _go(sim, g, best.pos, {"do": "war", "target": best.id}):
			return
	var hunt := float(r["hunt_hexes"]) * step
	for b in sim.groups:
		if b.kind != "bandits" or b.strength(sim.units) * 1.1 >= mine:
			continue
		for id in lord.holdings:
			if sim.world.by_id[id]["pos"].distance_to(b.pos) <= hunt:
				if _go(sim, g, b.pos, {"do": "hunt", "target": b.id, "until": sim.hours + CHASE_HOURS}):
					return
	if sim.world.by_id.has(g.home) and g.pos.distance_to(sim.world.by_id[g.home]["pos"]) > step:
		_go(sim, g, sim.world.by_id[g.home]["pos"], {"do": "home"})


## A day of his siege: assault once he has the works and the strength, else wait for hunger.
static func _siege_day(sim: WorldSim, g: Group, id: int) -> void:
	var s := Sieges.of(sim, id)
	if s.is_empty() or int(s["by"]) != g.id:
		g.plan = {} # lifted, or over
		return
	var m := sim.market_of(id)
	var def: Group = sim.garrisons.get(id)
	var theirs := def.strength(sim.units) if def != null else 0.0
	var hold := Sieges.hold(sim, id, g)
	if not Sieges.ready(sim, id, g) or g.strength(sim.units) < theirs * hold * float(Sieges.rules()["lords"]["assault_margin"]):
		return
	var won := true
	if def != null and def.fit_count() > 0:
		won = int(sim.fight_assault(g, def, hold)["winner"]) == 0
	Sieges.end(sim, id)
	g.plan = {}
	if won and sim.groups.has(g):
		sim.news.append("%s storms %s." % [g.name, m.settlement["name"]])
		sim.news.append(Hostile.act(sim, Hostile.choose(sim.rng), m, g, g.leader(), false))
	else:
		sim.news.append("The assault on %s is thrown back." % m.settlement["name"])


## At the gates: fight the defenders; if they are beaten (or there are none), do one of the
## four things to the place.
static func _assault(sim: WorldSim, g: Group, settlement_id: int) -> void:
	if not sim.slot_of.has(settlement_id):
		return
	var m := sim.market_of(settlement_id)
	if m.ruined:
		return
	Population.call_levy(sim, m)
	var def: Group = sim.garrisons.get(m.id)
	var won := true
	if def != null and def.fit_count() > 0:
		won = int(sim.fight(g, def, sim.player_pos)["winner"]) == 0
	if won and sim.groups.has(g):
		var line := Hostile.act(sim, Hostile.choose(sim.rng), m, g, g.leader(), false)
		sim.news.append(line)
	Population.disband_levy(sim, m)


# --- bandits -------------------------------------------------------------------------

static func _bandit_plan(sim: WorldSim, g: Group) -> void:
	var b := bandit_rules()
	var step := _hex_px(sim)
	var mine := g.strength(sim.units)
	var reach := float(b["prey_hexes"]) * step
	for c in sim.groups:
		if (c.kind == "caravan" or c.kind == "settlers") and not c.naval and c.pos.distance_to(g.pos) <= reach and c.strength(sim.units) < mine:
			if _go(sim, g, c.pos, {"do": "prey", "target": c.id, "until": sim.hours + CHASE_HOURS}):
				return
	var lair := g.lair if g.lair != Vector2.INF else g.pos
	for i in 5:
		var p := lair + Vector2.from_angle(sim.rng.randf() * TAU) * sim.rng.randf() * float(b["roam_hexes"]) * step
		if sim.world.is_land(p) and _go(sim, g, p, {"do": "roam"}):
			return


## Two groups meet with hostile intent: they fight, the winner takes what it can.
static func _clash(sim: WorldSim, a: Group, b: Group) -> void:
	sim.fight(a, b, sim.player_pos)


## Bandit bands appear in the wilds until there are enough of them.
static func spawn_bandits(sim: WorldSim) -> void:
	var b := bandit_rules()
	var live := 0
	for m in sim.markets:
		if not m.ruined:
			live += 1
	var want := int(live * float(b["per_100_settlements"]) / 100.0)
	var have := 0
	for g in sim.groups:
		if g.kind == "bandits":
			have += 1
	var step := _hex_px(sim)
	for i in want - have:
		var lair := Vector2.INF
		for t in 50:
			var h := sim.rng.randi_range(0, sim.world.hex.count() - 1)
			if sim.world.terrain[h] <= 0.0:
				continue
			var p := sim.world.hex.centre(h)
			var free := true
			for m in sim.markets:
				if m.pos.distance_to(p) < float(b["lair_free_hexes"]) * step:
					free = false
					break
			if free:
				lair = p
				break
		if lair == Vector2.INF:
			continue
		var near: Market = null
		for m in sim.markets:
			if not m.ruined and (near == null or m.pos.distance_squared_to(lair) < near.pos.distance_squared_to(lair)):
				near = m
		var g := Group.new()
		g.id = sim._new_id()
		g.kind = "bandits"
		g.faction = near.culture
		g.pos = lair
		g.cargo = sim.db.zeros()
		g.basis = sim.db.zeros()
		g.gold = float(sim.rng.randi_range(int(b["gold"][0]), int(b["gold"][1])))
		var names: Array = b["names"]
		g.name = (names[sim.rng.randi() % names.size()] as String) % sim.units.random_name(sim.rng, near.culture, false)
		sim.units.raise_into(g, sim.rng, near.culture, b["template"], sim.rng.randi_range(int(b["men"][0]), int(b["men"][1])), Gender.troop_women(sim.world, near.settlement.get("clan", "")))
		g.apply_skills(Group.DEFAULT_SPEED, Group.DEFAULT_CAPACITY, sim.units)
		g.lair = lair
		sim.groups.append(g)

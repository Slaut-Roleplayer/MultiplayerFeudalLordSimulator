class_name Population
extends RefCounted
## Populations (rules in data/campaign/population.json, docs/population.md).
##
## The references are the starting population of each people and of the whole world. Every
## day each settlement grows or shrinks by the same rate as the rest of its people: slower as
## its people and the world fill up past their references, faster as they thin out. Only
## violence empties a place fast: militiamen killed or carried off, people enslaved or put to
## the sword. A settlement left with too few people is abandoned: its people leave as refugees
## for the nearest village of their people, and a ruin is left. The number of settlements
## stays the same: settlers leave the biggest town (of the same people, or of another if the
## player destroyed it) and found a new village on free, reachable land.

const PATH := "res://data/campaign/population.json"

static var _rules := {}


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _rules


## A village's militia at full strength: most of its able-bodied men.
static func militia_size(m: Market) -> int:
	return int(round(m.people * float(rules()["militia_share"])))


## The starting populations, by people and in all: the references. Called at setup.
static func set_references(sim: WorldSim) -> void:
	sim.ref_people = {}
	sim.ref_world = 0.0
	for m in sim.markets:
		sim.ref_people[m.culture] = float(sim.ref_people.get(m.culture, 0.0)) + m.people
		sim.ref_world += m.people


## The daily tick for every settlement.
static func day(sim: WorldSim) -> void:
	var r := rules()
	var now := {}
	var world_now := 0.0
	for m in sim.markets:
		if not m.ruined:
			now[m.culture] = float(now.get(m.culture, 0.0)) + m.people
			world_now += m.people
	var rate := {} # people -> daily growth
	for c in now:
		var ratio: float = (float(now[c]) / maxf(1.0, float(sim.ref_people.get(c, now[c]))) + world_now / maxf(1.0, sim.ref_world)) / 2.0
		rate[c] = float(r["growth_per_day"]) * (1.0 - ratio)
	for m in sim.markets:
		if m.ruined:
			continue
		var g: Group = sim.garrisons.get(m.id)
		if m.role == "village" and g != null:
			_count_losses(m, g)
		m.set_people(m.people * (1.0 + float(rate[m.culture])))
		if m.role == "village" and g != null:
			_refill(sim, m, g)
		if m.people < float(r["abandon_below"]):
			abandon(sim, m, m.settlement.get("last_raider", "") == "player")


## Militiamen who fell or were carried off since the last count are people lost.
static func _count_losses(m: Market, g: Group) -> void:
	var men := g.troop_count()
	if men < g.militia_seen:
		m.set_people(m.people - (g.militia_seen - men))
	g.militia_seen = men


static func _refill(sim: WorldSim, m: Market, g: Group) -> void:
	var gap := militia_size(m) - g.troop_count()
	if gap > 0:
		var n := ceili(gap * float(rules()["militia_refill"]))
		sim.units.raise_into(g, sim.rng, m.culture, "militia", n)
	g.militia_seen = g.troop_count()


## The player, having beaten a settlement's defenders, puts its people to the sword.
static func put_to_sword(m: Market) -> int:
	var dead := int(round(m.people * float(rules()["put_to_sword"])))
	m.set_people(m.people - dead)
	m.settlement["last_raider"] = "player"
	return dead


## The player carries off up to `n` villagers as prisoners. Returns how many.
static func enslave(m: Market, g: Group, n: int) -> int:
	n = mini(n, mini(g.captive_room(), int(m.people)))
	if n <= 0:
		return 0
	m.set_people(m.people - n)
	var k := UnitDB.make_key(m.culture, "fighter", false, false, "novice")
	g.prisoners[k] = int(g.prisoners.get(k, 0)) + n
	m.settlement["last_raider"] = "player"
	return n


# --- a settlement lost ------------------------------------------------------------------

## The settlement is abandoned: a ruin stays, its people and what is left of its defenders
## leave as refugees, and settlers set out to found a village elsewhere.
static func abandon(sim: WorldSim, m: Market, by_player: bool) -> void:
	var g: Group = sim.garrisons.get(m.id)
	var people := int(m.people)
	m.ruin()
	sim.garrisons.erase(m.id)
	var to := _nearest_village(sim, m.pos, m.culture, m)
	if to != null and people > 0:
		var refugees := g if g != null else Group.new()
		refugees.kind = "refugees"
		refugees.name = "Refugees from %s" % m.settlement["name"]
		refugees.people = people
		refugees.journey = {"kind": "refugees", "to": to.slot, "from": m.id}
		_set_off(sim, refugees, m, to.pos)
	_send_settlers(sim, m, by_player)


static func _nearest_village(sim: WorldSim, p: Vector2, culture: String, not_this: Market) -> Market:
	var best: Market = null
	for v in sim.markets:
		if v == not_this or v.ruined or v.role != "village" or v.culture != culture:
			continue
		if best == null or v.pos.distance_squared_to(p) < best.pos.distance_squared_to(p):
			best = v
	return best


static func _set_off(sim: WorldSim, g: Group, from: Market, to: Vector2) -> void:
	g.id = sim._new_id() if g.id == 0 else g.id
	g.faction = from.culture
	g.pos = from.pos
	g.at = -1
	g.target = -1
	if g.cargo.size() < sim.db.count():
		g.cargo = sim.db.zeros()
		g.basis = sim.db.zeros()
	g.apply_skills(Group.DEFAULT_SPEED, Group.DEFAULT_CAPACITY, sim.units)
	g.set_route(sim.world.find_route(from.pos, to))
	sim.groups.append(g)


## Settlers from the biggest town of the people (of another people when the player
## destroyed the settlement) go to found a new village.
static func _send_settlers(sim: WorldSim, lost: Market, by_player: bool) -> void:
	var r := rules()
	var origin: Market = null
	for towns_only in [true, false]: # a city if the people have one, else any of their places
		for t in sim.markets:
			if t.ruined or t == lost or (towns_only and t.role != "town") or (t.culture == lost.culture) == by_player:
				continue
			if origin == null or t.people > origin.people:
				origin = t
		if origin != null:
			break
	if origin == null:
		return
	var site := site_for(sim, origin)
	if site == Vector2.INF:
		return
	var n := mini(sim.rng.randi_range(int(r["settlers"][0]), int(r["settlers"][1])), int(origin.people * float(r["settlers_max_share"])))
	origin.set_people(origin.people - n)
	var g := Group.new()
	g.kind = "settlers"
	g.name = "Settlers from %s" % origin.settlement["name"]
	g.people = n
	g.clan = origin.settlement.get("clan", "")
	sim.units.raise_into(g, sim.rng, origin.culture, "militia", int(round(n * float(r["militia_share"]))))
	g.journey = {"kind": "settlers", "at": site, "from": origin.id, "culture": origin.culture}
	_set_off(sim, g, origin, site)


## Where settlers from `origin` found their village: of `samples` random hexes near their
## town, the best by free land around, good ground, fresh water, a road nearby and the way
## home, plus a random part so no pattern shows; it must be reachable on foot.
## Vector2.INF if nowhere will do.
static func site_for(sim: WorldSim, origin: Market) -> Vector2:
	var w := sim.world
	var p: Dictionary = rules()["site"]
	var step := w.hex.centre(0).distance_to(w.hex.centre(w.hex.neighbours(0)[0])) # px per hex
	var home: int = w.settlement_hex.get(origin.id, w.hex_at(origin.pos))
	var area := w.hex.within(home, int(p["search_hexes"]))
	var scored := []
	for i in int(p["samples"]):
		var h := area[sim.rng.randi_range(0, area.size() - 1)]
		var cost := w.terrain[h]
		if cost <= 0.0 or w.river[h] >= 2 or cost > float(p["max_cost"]):
			continue # water, the river itself, or mountains
		var at := w.hex.centre(h)
		var free := INF
		for m in sim.markets:
			free = minf(free, m.pos.distance_to(at) / step)
		if free < float(p["min_free_hexes"]):
			continue
		var wet := false
		for j in w.hex.within(h, 1):
			if w.river[j] >= 1 or w.water[j] > 0 or w.terrain[j] <= 0.0:
				wet = true
		var score := float(p["per_free_hex"]) * minf(free, float(p["free_cap_hexes"])) \
			+ float(p["per_cost"]) * cost \
			+ (float(p["water"]) if wet else 0.0) \
			+ (float(p["road"]) if w.roads.nearest(at, int(p["road_hexes"])) >= 0 else 0.0) \
			+ float(p["per_hex_from_home"]) * origin.pos.distance_to(at) / step \
			+ sim.rng.randf() * float(p["noise"])
		scored.append([score, at])
	scored.sort_custom(func(x, y): return x[0] > y[0])
	for i in mini(5, scored.size()):
		if w.find_route(origin.pos, scored[i][1])["points"].size() >= 2:
			return scored[i][1]
	return Vector2.INF


## Refugees and settlers at the end of their road.
static func arrive(sim: WorldSim, g: Group) -> void:
	sim.groups.erase(g)
	match g.journey.get("kind", ""):
		"refugees":
			var to: Market = sim.markets[int(g.journey["to"])]
			if to.ruined:
				to = _nearest_village(sim, g.pos, g.faction, null)
				if to == null:
					return
			to.set_people(to.people + g.people)
			var militia: Group = sim.garrisons.get(to.id)
			if militia != null:
				for k in g.troops:
					militia.add_men(sim.units, k, int(g.troops[k]), {})
				for id in g.items:
					militia.add_item(id, int(g.items[id]))
				militia.militia_seen = militia.troop_count()
		"settlers":
			found_village(sim, g)


## A new village where the settlers stop: of their people and their town's clan, its
## people the settlers, its militia their men.
static func found_village(sim: WorldSim, g: Group) -> Market:
	var w := sim.world
	var culture: String = g.journey["culture"]
	var pattern: Dictionary = {}
	for m in sim.markets:
		if m.role == "village" and m.culture == culture and not m.ruined:
			pattern = m.settlement
			break
	var centre: Market = null
	for m in sim.markets:
		if m.role != "village" and not m.ruined and (centre == null or m.pos.distance_squared_to(g.pos) < centre.pos.distance_squared_to(g.pos)):
			centre = m
	var id := 0
	for s in w.settlements:
		id = maxi(id, int(s["id"]))
	id += 1
	var founder := sim.units.random_name(sim.rng, culture, false)
	var s := {"id": id, "name": "%s's steading" % founder, "role": "village", "source_kind": "village",
		"x": g.pos.x, "y": g.pos.y, "pos": g.pos, "hex": w.hex_at(g.pos), "clan": g.clan, "faction": culture,
		"population": g.people, "defences": "none",
		"livelihood": pattern.get("livelihood", "farming"), "note": "", "produces": pattern.get("produces", []),
		"food": pattern.get("food", ""), "villages": [], "bound_to": centre.id if centre != null else 0}
	w.settlements.append(s)
	w.by_id[id] = s
	w.settlement_hex[id] = s["hex"]
	if centre != null:
		centre.settlement["villages"].append(id)
	var m := sim.add_market(s)
	var militia := g
	militia.kind = "garrison"
	militia.name = "Militia of %s" % s["name"]
	militia.home = id
	militia.faction = culture
	militia.landed = true
	militia.people = 0
	militia.journey = {}
	militia.pos = m.pos
	militia.at = m.slot
	militia.militia_seen = militia.troop_count()
	sim.garrisons[id] = militia
	return m

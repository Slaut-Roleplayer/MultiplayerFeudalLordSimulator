class_name Population
extends RefCounted
## Settlement populations (rules in data/campaign/population.json, docs/population.md).
##
## Every day each settlement grows or shrinks toward its reference population (its starting
## one), more slowly as its own, its culture's and the world's population stand above their
## references, and never past 75%-150% of its reference by itself. Only violence brings a
## village lower: militiamen killed or carried off, villagers enslaved or put to the sword.
## A village that falls under a quarter of its reference is abandoned: its people leave as
## refugees for the nearest village of their culture, and a ruin is left. The number of
## settlements stays the same: settlers leave the most crowded town (of the same culture,
## or of another if the player destroyed the village) and found a new village.

const PATH := "res://data/campaign/population.json"

static var _rules := {}


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _rules


## A village's militia at full strength: most of its able-bodied men.
static func militia_size(m: Market) -> int:
	return int(round(m.people * float(rules()["militia_share"])))


## The daily tick for every settlement.
static func day(sim: WorldSim) -> void:
	var r := rules()
	var now := {}
	var refs := {}
	var world_now := 0.0
	var world_ref := 0.0
	for m in sim.markets:
		if m.ruined:
			continue
		now[m.culture] = float(now.get(m.culture, 0.0)) + m.people
		refs[m.culture] = float(refs.get(m.culture, 0.0)) + m.ref_people
		world_now += m.people
		world_ref += m.ref_people
	var lo := float(r["natural_bounds"][0])
	var hi := float(r["natural_bounds"][1])
	for m in sim.markets:
		if m.ruined:
			continue
		var g: Group = sim.garrisons.get(m.id)
		if m.role == "village" and g != null:
			_count_losses(m, g)
		var ratio: float = (m.people / maxf(1.0, m.ref_people) + float(now[m.culture]) / maxf(1.0, float(refs[m.culture])) + world_now / maxf(1.0, world_ref)) / 3.0
		var delta := m.people * float(r["growth_per_day"]) * (1.0 - ratio)
		var n := m.people + delta
		if delta > 0.0:
			n = minf(n, maxf(m.people, hi * m.ref_people))
		else:
			n = maxf(n, minf(m.people, lo * m.ref_people))
		m.set_people(n)
		if m.role == "village" and g != null:
			_refill(sim, m, g)
		if m.role == "village" and m.people < float(r["ruin_below"]) * m.ref_people:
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


## The player, having beaten a village's militia, puts its people to the sword.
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


# --- a village lost ------------------------------------------------------------------

## The village is abandoned: a ruin stays, its people and what is left of its militia leave
## as refugees, and settlers set out to found a village elsewhere.
static func abandon(sim: WorldSim, m: Market, by_player: bool) -> void:
	var g: Group = sim.garrisons.get(m.id)
	var people := int(m.people)
	var lost_ref := m.ref_people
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
	_send_settlers(sim, m, lost_ref, by_player)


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


## Settlers from the most crowded town (by people over reference) of the culture, or of
## another culture when the player destroyed the village, go to found a new one.
static func _send_settlers(sim: WorldSim, lost: Market, lost_ref: float, by_player: bool) -> void:
	var origin: Market = null
	for towns_only in [true, false]: # a city if the people have one, else any of their places
		for t in sim.markets:
			if t.ruined or t == lost or (towns_only and t.role != "town") or (t.culture == lost.culture) == by_player:
				continue
			if origin == null or t.people / t.ref_people > origin.people / origin.ref_people:
				origin = t
		if origin != null:
			break
	if origin == null:
		return
	var site := _site(sim, origin)
	if site == Vector2.INF:
		return
	var n := int(minf(lost_ref * float(rules()["settlers_share"]), origin.people * 0.2))
	origin.set_people(origin.people - n)
	var g := Group.new()
	g.kind = "settlers"
	g.name = "Settlers from %s" % origin.settlement["name"]
	g.people = n
	g.clan = origin.settlement.get("clan", "")
	sim.units.raise_into(g, sim.rng, origin.culture, "militia", int(round(n * float(rules()["militia_share"]))))
	g.journey = {"kind": "settlers", "at": site, "from": origin.id, "ref": lost_ref, "culture": origin.culture}
	_set_off(sim, g, origin, site)


## A place for a new village, for now anywhere on land the settlers can walk to, off the
## rivers and a few hexes from any other settlement. Vector2.INF if none was found.
static func _site(sim: WorldSim, origin: Market) -> Vector2:
	var w := sim.world
	var keep := float(rules()["new_village_min_hexes"]) * w.hex.unit
	for i in 200:
		var h := sim.rng.randi_range(0, w.hex.count() - 1)
		if w.terrain[h] <= 0.0 or w.river[h] >= 2:
			continue
		var p := w.hex.centre(h)
		var crowded := false
		for m in sim.markets:
			if m.pos.distance_to(p) < keep:
				crowded = true
				break
		if crowded:
			continue
		if w.find_route(origin.pos, p)["points"].size() >= 2:
			return p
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


## A new village where the settlers stop: of their culture and clan, with the lost
## village's reference population, its people the settlers, its militia their men.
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
		"population": g.people, "ref_population": float(g.journey["ref"]), "defences": "none",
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

class_name Population
extends RefCounted
## Populations (rules in data/campaign/population.json, docs/population.md).
##
## The references are the starting population of each people and of the whole world. Every
## day each settlement grows or shrinks by the same rate as the rest of its people: slower as
## its people and the world fill up past their references, faster as they thin out. Only
## violence empties a place fast: levies killed or carried off, people enslaved or put to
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


## The levy: in war, a tenth of the people thrown a hatchet or a spear.
static func levy_size(m: Market) -> int:
	return int(m.people * float(rules()["militia_share"]))


## A town's or castle's garrison of soldiers at full strength (none in villages).
static func garrison_size(m: Market) -> int:
	var gr: Dictionary = rules()["garrison"]
	if not gr.has(m.role):
		return 0
	var r: Dictionary = gr[m.role]
	var k := float(gr["defences"].get(m.settlement.get("defences", "none"), 1.0))
	return clampi(int((float(r["base"]) + m.people / float(r["per_people"])) * k), int(r["min"]), int(r["max"]))


## War at the gates: the levy joins the garrison. Its men are the novices of the group
## (garrison soldiers are trained or better). Spirits are those of the mix.
static func call_levy(sim: WorldSim, m: Market) -> void:
	var g: Group = sim.garrisons.get(m.id)
	if g == null or g.levied > 0:
		return
	var pros := g.troop_count()
	sim.units.raise_into(g, sim.rng, m.culture, rules()["levy_template"], levy_size(m), Gender.troop_women(sim.world, m.settlement.get("clan", "")))
	var n := g.troop_count() - pros
	g.levied = n
	g.pos = m.pos
	g.morale = (pros * 50.0 + n * float(rules()["levy_morale"])) / maxf(1.0, pros + n)


## The fight is over: the levies who are left go home; those who fell or were carried off
## are people lost.
static func disband_levy(sim: WorldSim, m: Market) -> void:
	var g: Group = sim.garrisons.get(m.id)
	if g == null or g.levied <= 0:
		return
	var back := 0
	for k in g.troops.keys():
		if sim.units.unit(k)["rank"] == 0:
			var n := int(g.troops[k])
			back += n
			g.remove_men(sim.units, k, n)
	for id in g.items.keys():
		g.items.erase(id) # their clubs and gambesons go home with them
	m.set_people(m.people - maxi(0, g.levied - back))
	g.levied = 0
	g.morale = 50.0


## How strong a place's defence would be: its garrison and its levy.
static func defence_strength(sim: WorldSim, m: Market) -> float:
	var g: Group = sim.garrisons.get(m.id)
	var s := g.strength(sim.units) if g != null else 0.0
	if g == null or g.levied == 0:
		s += levy_size(m) * levy_man(sim) * Upkeep.battle_factor_at(float(rules()["levy_morale"]))
	return s


static var _levy_man := 0.0


## The strength of one levy man.
static func levy_man(sim: WorldSim) -> float:
	if _levy_man == 0.0:
		var g := Group.new()
		sim.units.raise_into(g, sim.rng, "torc", rules()["levy_template"], 100)
		_levy_man = g.strength(sim.units) / 100.0
	return _levy_man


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
		if g != null and not sim.sieges.has(m.id):
			disband_levy(sim, m) # whoever fought today has gone home (unless the place is besieged)
		m.set_people(m.people * (1.0 + float(rate[m.culture])))
		if g != null:
			_refill(sim, m, g)
		_prosper(sim, m, float(now[m.culture]) / maxf(1.0, float(sim.ref_people.get(m.culture, now[m.culture]))))
		if m.people < float(r["abandon_below"]):
			abandon(sim, m, m.settlement.get("last_raider", "") == "player")


## The garrison makes up its losses, a little a day.
static func _refill(sim: WorldSim, m: Market, g: Group) -> void:
	var gap := garrison_size(m) - g.troop_count()
	if gap > 0:
		sim.units.raise_into(g, sim.rng, m.culture, "garrison", ceili(gap * float(rules()["garrison"]["refill"])), Gender.troop_women(sim.world, m.settlement.get("clan", "")))


# --- prosperity and disasters ----------------------------------------------------------

## Prosperity grows a little every day; the higher it and the people stand above their
## references, the likelier a disaster.
static func _prosper(sim: WorldSim, m: Market, crowding: float) -> void:
	var p: Dictionary = rules()["prosperity"]
	m.prosperity = minf(float(p["max"]), m.prosperity + float(p["growth_per_day"]))
	if sim.rng.randf() < disaster_chance(m, crowding):
		disaster(sim, m, _pick(sim.rng, rules()["disasters"]["list"]))


## The daily chance of a disaster: the more prosperous the place and the more crowded its
## people (people over their reference), the likelier.
static func disaster_chance(m: Market, crowding: float) -> float:
	var d: Dictionary = rules()["disasters"]
	var ref := float(rules()["prosperity"]["reference"])
	return float(d["per_year"]) / float(Lords.rules()["life"]["year_days"]) * (1.0
		+ float(d["prosperity_weight"]) * maxf(0.0, m.prosperity / ref - 1.0)
		+ float(d["crowding_weight"]) * maxf(0.0, crowding - 1.0))


static func _pick(rng: RandomNumberGenerator, list: Array) -> Dictionary:
	var total := 0.0
	for x in list:
		total += float(x["weight"])
	var r := rng.randf() * total
	for x in list:
		r -= float(x["weight"])
		if r <= 0.0:
			return x
	return list[0]


## A tornado, a drought, a flood, an epidemic, a fire: people die and prosperity falls.
static func disaster(sim: WorldSim, m: Market, d: Dictionary) -> void:
	var share := sim.rng.randf_range(float(d["people"][0]), float(d["people"][1]))
	m.set_people(m.people * (1.0 - share))
	m.prosperity = maxf(0.0, m.prosperity + float(d["prosperity"]))
	sim.news.append((d["text"] as String) % m.settlement["name"])


## Ransacked: the raiders take what is worth taking from every home, and prosperity falls.
## Returns the silver taken.
static func ransack(m: Market) -> float:
	var p: Dictionary = rules()["prosperity"]
	var silver := floorf(m.people * float(p["silver_per_person"]) * m.prosperity / float(p["reference"]))
	m.prosperity = maxf(0.0, m.prosperity + float(p["ransack"]))
	return silver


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
	send_settlers(sim, origin, site)


## Settlers leave `origin` for `site` (settlers people, at most settlers_max_share of the
## town; settlers × militia_share of them armed) and set off. The group on the map.
static func send_settlers(sim: WorldSim, origin: Market, site: Vector2, founder := "") -> Group:
	var r := rules()
	var n := mini(sim.rng.randi_range(int(r["settlers"][0]), int(r["settlers"][1])), int(origin.people * float(r["settlers_max_share"])))
	origin.set_people(origin.people - n)
	var g := Group.new()
	g.kind = "settlers"
	g.name = "Settlers from %s" % origin.settlement["name"]
	g.people = n
	g.clan = origin.settlement.get("clan", "")
	sim.units.raise_into(g, sim.rng, origin.culture, "militia", int(round(n * float(r["militia_share"]))), Gender.troop_women(sim.world, g.clan))
	g.journey = {"kind": "settlers", "at": site, "from": origin.id, "culture": origin.culture}
	if founder != "":
		g.journey["founder"] = founder
	_set_off(sim, g, origin, site)
	return g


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
			_settle_people(sim, g, sim.garrisons.get(to.id))
		"settlers":
			var m := found_village(sim, g)
			_settle_people(sim, g, sim.garrisons.get(m.id))


## The characters of a group that is no more go to live in `to`.
static func _settle_people(sim: WorldSim, g: Group, to: Group) -> void:
	var people: Array[Hero] = []
	people.append_array(g.heroes)
	people.append_array(g.household)
	for h in people:
		if to != null:
			sim.place(h, to)
		else:
			sim.leave(h)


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
	var founder: String = g.journey.get("founder", sim.units.random_name(sim.rng, culture, false))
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
	var militia := Group.new()
	militia.id = sim._new_id()
	militia.kind = "garrison"
	militia.name = "Levy of %s" % s["name"]
	militia.home = id
	militia.faction = culture
	militia.landed = true
	militia.pos = m.pos
	militia.at = m.slot
	sim.garrisons[id] = militia
	return m

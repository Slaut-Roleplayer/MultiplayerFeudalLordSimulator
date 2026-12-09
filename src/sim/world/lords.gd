class_name Lords
extends RefCounted
## Lords (rules in data/lords/lords.json, docs/lords.md).
##
## Every town and castle has a lord, who also holds the villages bound to it. He has a family
## (a wife or not, children or not, brothers and sisters, parents), all characters whose
## lives move on: once a year they age, may die, and wives may bear children; a dead lord's
## heir takes his lands and his army. A lord's income is a little silver per person living
## in his settlements; with it he hires men and pays their wages. His army is a group on the
## map (WarbandAI): it hunts bandits near his lands and, once nearly full, goes to war.

const PATH := "res://data/lords/lords.json"

static var _rules := {}


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _rules


## A lord for every town and castle, with its villages, his family and his army.
static func setup(sim: WorldSim) -> void:
	var r := rules()
	for m in sim.markets:
		if m.role == "village" or m.ruined:
			continue
		var lord := Hero.generate(sim.rng, sim.units, sim._new_id(), m.culture, "lord")
		lord.clan = m.settlement.get("clan", "")
		lord.female = false
		lord.name = sim.units.random_name(sim.rng, m.culture, false)
		lord.noble = true
		sim.add_character(lord)
		_family(sim, lord)
		lord.holdings.append(m.id)
		m.settlement["lord"] = lord.id
		for vid in m.settlement.get("villages", []):
			if sim.slot_of.has(vid):
				lord.holdings.append(int(vid))
				sim.market_of(vid).settlement["lord"] = lord.id
		var army := Group.new()
		army.id = sim._new_id()
		army.kind = "lord"
		army.faction = m.culture
		army.clan = lord.clan
		army.landed = true
		army.home = m.id
		army.pos = m.pos
		army.cargo = sim.db.zeros()
		army.basis = sim.db.zeros()
		army.gold = float(r["start_gold"])
		army.heroes.append(lord)
		sim.units.raise_into(army, sim.rng, m.culture, r["recruit"]["template"], int(army.size_limit(sim.db) * float(r["start_army_share"])))
		army.apply_skills(Group.DEFAULT_SPEED, Group.DEFAULT_CAPACITY, sim.units)
		_name_army(sim, army)
		sim.groups.append(army)
		sim.armies[lord.id] = army


static func _name_army(sim: WorldSim, army: Group) -> void:
	var lord := army.leader()
	var seat: Dictionary = sim.world.by_id.get(army.home, {})
	army.name = "%s of %s" % [lord.name, seat.get("name", "nowhere")] if not seat.is_empty() else "%s, landless" % lord.name


# --- families ------------------------------------------------------------------------

static func _person(sim: WorldSim, culture: String, female: bool, age: int, clan: String) -> Hero:
	var h := Hero.generate(sim.rng, sim.units, sim._new_id(), culture, "warrior")
	h.female = female
	h.name = sim.units.random_name(sim.rng, culture, female)
	h.age = maxi(0, age)
	h.clan = clan
	h.noble = true
	h.equipment = {}
	sim.add_character(h)
	return h


static func _family(sim: WorldSim, lord: Hero) -> void:
	var f: Dictionary = rules()["family"]
	var c := lord.culture
	var rng := sim.rng
	var father := _person(sim, c, false, lord.age + rng.randi_range(20, 35), lord.clan)
	var mother := _person(sim, c, true, father.age - rng.randi_range(0, 8), lord.clan)
	marry(father, mother)
	father.alive = father.age < 75 and rng.randf() < float(f["father_alive"])
	mother.alive = mother.age < 75 and rng.randf() < float(f["mother_alive"])
	_add_child(father, mother, lord)
	for i in rng.randi_range(int(f["siblings"][0]), int(f["siblings"][1])):
		var sib := _person(sim, c, rng.randf() < 0.5, lord.age + rng.randi_range(-10, 10), lord.clan)
		_add_child(father, mother, sib)
	if rng.randf() < float(f["spouse"]) and lord.age >= 18:
		var wife := _person(sim, c, true, lord.age - rng.randi_range(0, 10), lord.clan)
		marry(lord, wife)
		var kids := rng.randi_range(int(f["children"][0]), int(f["children"][1]))
		for i in kids:
			var age := rng.randi_range(0, maxi(0, wife.age - 17))
			_add_child(lord, wife, _person(sim, c, rng.randf() < 0.5, age, lord.clan))


static func marry(a: Hero, b: Hero) -> void:
	a.spouse = b.id
	b.spouse = a.id


static func _add_child(father: Hero, mother: Hero, child: Hero) -> void:
	child.father = father.id
	child.mother = mother.id if mother != null else 0
	father.children.append(child.id)
	if mother != null:
		mother.children.append(child.id)


## Brothers and sisters: the other children of the same father.
static func siblings(sim: WorldSim, h: Hero) -> Array[Hero]:
	var out: Array[Hero] = []
	var dad := sim.character(h.father)
	if dad != null:
		for id in dad.children:
			if id != h.id:
				out.append(sim.character(id))
	return out


# --- the day -------------------------------------------------------------------------

## A lord's taxes: a little silver per person in his settlements, more where they prosper.
static func income(sim: WorldSim, lord: Hero) -> float:
	var t := 0.0
	var ref := float(Population.rules()["prosperity"]["reference"])
	for id in lord.holdings:
		var m := sim.market_of(id)
		if not m.ruined:
			t += m.people * m.prosperity / ref
	return t * float(rules()["income_per_person"])


## Every lord gets his income and hires men (his men's wages are paid with everyone's).
static func day(sim: WorldSim) -> void:
	var rc: Dictionary = rules()["recruit"]
	for id in sim.armies.keys():
		var army: Group = sim.armies[id]
		var lord := army.leader()
		if not sim.groups.has(army): # beaten to the last man: he raises a new army at home
			var seat: Dictionary = sim.world.by_id.get(army.home, {})
			if seat.is_empty() or lord.holdings.is_empty():
				continue
			army.pos = seat["pos"]
			army.path = PackedVector2Array()
			army.plan = {}
			sim.groups.append(army)
		var inc := income(sim, lord)
		army.gold += inc
		var hire := 0
		var limit := army.size_limit(sim.db)
		while hire < int(rc["per_day"]) and army.troop_count() < limit and army.gold >= float(rc["cost_per_man"]) \
				and army.wages(sim.units) + sim.units.wage_of_template(rc["template"]) <= inc * float(rc["wages_of_income"]):
			sim.units.raise_into(army, sim.rng, lord.culture, rc["template"], 1)
			army.gold -= float(rc["cost_per_man"])
			hire += 1
		if hire > 0:
			army.apply_skills(Group.DEFAULT_SPEED, Group.DEFAULT_CAPACITY, sim.units)
	if sim.day % int(rules()["life"]["year_days"]) == 0 and sim.day > 0:
		year(sim)


## Wants war: an army nearly as big as its lord may lead.
static func wants_war(sim: WorldSim, army: Group) -> bool:
	return army.troop_count() >= army.size_limit(sim.db) * float(rules()["war"]["full_share"])


# --- lives move on -------------------------------------------------------------------

## A year for every noble: older, perhaps dead, perhaps a new child.
static func year(sim: WorldSim) -> void:
	var l: Dictionary = rules()["life"]
	var living: Array[Hero] = []
	for id in sim.characters:
		var h: Hero = sim.characters[id]
		if h.noble and h.alive:
			living.append(h)
	for h in living:
		h.age += 1
		if sim.rng.randf() < _death_chance(h.age, l["death_per_year"]):
			die(sim, h)
	for h in living:
		if not h.alive or not h.female or h.spouse == 0:
			continue
		var husband := sim.character(h.spouse)
		if husband == null or not husband.alive:
			continue
		if h.age >= int(l["fertile"][0]) and h.age <= int(l["fertile"][1]) and sim.rng.randf() < float(l["birth_per_year"]):
			_add_child(husband, h, _person(sim, husband.culture, sim.rng.randf() < 0.5, 0, husband.clan))


static func _death_chance(age: int, table: Array) -> float:
	var p := 0.0
	for row in table:
		if age >= int(row[0]):
			p = float(row[1])
	return p


## A noble dies; a lord's lands and army go to his heir.
static func die(sim: WorldSim, h: Hero) -> void:
	h.alive = false
	if h.holdings.is_empty() and not sim.armies.has(h.id):
		return
	var heir := heir_of(sim, h)
	if heir == null:
		heir = _person(sim, h.culture, false, sim.rng.randi_range(20, 45), h.clan) # a kinsman from afar
	inherit(sim, h, heir)


## Eldest son, else eldest daughter, else a brother or sister, else the widow.
static func heir_of(sim: WorldSim, h: Hero) -> Hero:
	var kids: Array[Hero] = []
	for id in h.children:
		var c := sim.character(id)
		if c != null and c.alive:
			kids.append(c)
	kids.sort_custom(func(a: Hero, b: Hero) -> bool: return a.age > b.age)
	for want_son in [true, false]:
		for c in kids:
			if c.female != want_son:
				return c
	for s in siblings(sim, h):
		if s != null and s.alive:
			return s
	var w := sim.character(h.spouse)
	return w if w != null and w.alive else null


static func inherit(sim: WorldSim, dead: Hero, heir: Hero) -> void:
	for id in dead.holdings:
		heir.holdings.append(id)
		sim.world.by_id[id]["lord"] = heir.id
	dead.holdings.clear()
	var army: Group = sim.armies.get(dead.id)
	if army != null:
		sim.armies.erase(dead.id)
		army.heroes.erase(dead)
		army.heroes.insert(0, heir)
		sim.armies[heir.id] = army
		if not heir.holdings.is_empty():
			army.home = heir.holdings[0]
		_name_army(sim, army)
	sim.add_character(heir)


## A settlement changes hands.
static func give(sim: WorldSim, settlement_id: int, to: Hero) -> void:
	var s: Dictionary = sim.world.by_id[settlement_id]
	var before := sim.character(int(s.get("lord", 0)))
	if before != null:
		before.holdings.erase(settlement_id)
	to.holdings.append(settlement_id)
	s["lord"] = to.id
	s["clan"] = to.clan
	sim.market_of(settlement_id).settlement["clan"] = to.clan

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
		var law := Gender.law_of(sim.world, lord.clan)
		var fav := Gender.favoured(law)
		lord.female = fav == "female" or (fav == "" and sim.rng.randf() < 0.5)
		lord.name = sim.units.random_name(sim.rng, m.culture, lord.female)
		lord.gender_opinion = Gender.opinion_for(sim.world, lord.clan, sim.rng)
		lord.noble = true
		sim.add_character(lord)
		sim.place(lord, sim.garrisons[m.id]) # at home until his army is raised
		_blood_family(sim, lord, sim.garrisons[m.id])
		lord.holdings.append(m.id)
		m.settlement["lord"] = lord.id
		for vid in m.settlement.get("villages", []):
			if sim.slot_of.has(vid):
				lord.holdings.append(int(vid))
				sim.market_of(vid).settlement["lord"] = lord.id
		make_army(sim, lord, m.id, float(r["start_army_share"]))
	# once every lord's kin exists, partners can come from other houses
	for id in sim.armies.keys():
		_partners_and_children(sim, sim.armies[id].leader())


## An army for a lord, raised at a settlement of his, a share full.
static func make_army(sim: WorldSim, lord: Hero, seat_id: int, share: float) -> Group:
	var m := sim.market_of(seat_id)
	var r := rules()
	var army := Group.new()
	army.id = sim._new_id()
	army.kind = "lord"
	army.faction = lord.culture
	army.clan = lord.clan
	army.landed = true
	army.home = seat_id
	army.pos = m.pos
	army.cargo = sim.db.zeros()
	army.basis = sim.db.zeros()
	army.gold = float(r["start_gold"])
	sim.place(lord, army, true)
	sim.units.raise_into(army, sim.rng, lord.culture, r["recruit"]["template"], int(army.size_limit(sim.db) * share))
	army.apply_skills(Group.DEFAULT_SPEED, Group.DEFAULT_CAPACITY, sim.units)
	_name_army(sim, army)
	sim.groups.append(army)
	sim.armies[lord.id] = army
	return army


static func _name_army(sim: WorldSim, army: Group) -> void:
	var lord := army.leader()
	var seat: Dictionary = sim.world.by_id.get(army.home, {})
	army.name = "%s of %s" % [lord.name, seat.get("name", "nowhere")] if not seat.is_empty() else "%s, landless" % lord.name


# --- families ------------------------------------------------------------------------

## A new noble (or a slave of a household), in the group `where`.
static func _person(sim: WorldSim, culture: String, female: bool, age: int, clan: String, where: Group) -> Hero:
	var h := Hero.generate(sim.rng, sim.units, sim._new_id(), culture, "warrior")
	h.female = female
	h.name = sim.units.random_name(sim.rng, culture, female)
	h.age = maxi(0, age)
	h.clan = clan
	h.noble = true
	h.equipment = {}
	h.gender_opinion = Gender.opinion_for(sim.world, clan, sim.rng)
	sim.add_character(h)
	sim.place(h, where)
	return h


## Parents (living or not) and brothers and sisters.
static func _blood_family(sim: WorldSim, lord: Hero, home: Group) -> void:
	var f: Dictionary = rules()["family"]
	var c := lord.culture
	var rng := sim.rng
	var father := _person(sim, c, false, lord.age + rng.randi_range(20, 35), lord.clan, home)
	var mother := _person(sim, c, true, father.age - rng.randi_range(0, 8), lord.clan, home)
	Gender.unite(sim.world, father, mother, rng)
	father.alive = father.age < 75 and rng.randf() < float(f["father_alive"])
	mother.alive = mother.age < 75 and rng.randf() < float(f["mother_alive"])
	for p in [father, mother]:
		if not p.alive:
			sim.leave(p)
	_add_child(sim, father, mother, lord)
	for i in rng.randi_range(int(f["siblings"][0]), int(f["siblings"][1])):
		var sib := _person(sim, c, girl(sim, c), lord.age + rng.randi_range(-10, 10), lord.clan, home)
		_add_child(sim, father, mother, sib)
	if not father.alive: # what the dead father owned is the lord's now
		_pass_owned(sim, father, [lord])
	if not mother.alive:
		_pass_owned(sim, mother, [lord])


## A spouse among equals; under an owning law, the people the lord owns. Partners are taken
## from other houses (daughters, sisters, sons, brothers of other lords) where any are free,
## else they are slaves. Then the children.
static func _partners_and_children(sim: WorldSim, lord: Hero) -> void:
	var f: Dictionary = rules()["family"]
	var rng := sim.rng
	if lord.age < 18:
		return
	var law := Gender.law_of(sim.world, lord.clan)
	var partners: Array[Hero] = []
	var want := 0
	if Gender.owns(law):
		var g: Dictionary = Gender.rules()
		want = rng.randi_range(int(g["owned_at_start"][0]), int(g["owned_at_start"][1]))
	elif rng.randf() < float(f["spouse"]):
		want = 1
	var home: Group = sim.garrisons.get(lord.holdings[0]) if not lord.holdings.is_empty() else sim.group_by_id(lord.group_id)
	for i in want:
		var p := _find_partner(sim, lord, home)
		if p.owner != 0: # given (or sold) by the kin who owned her
			Gender.set_owner(sim.world, p, null, sim)
		Gender.unite(sim.world, lord, p, rng)
		# the owned travel with their owner; a spouse keeps the house
		sim.place(p, sim.group_by_id(lord.group_id) if p.owner == lord.id else home)
		if p.spouse == lord.id or p.bred:
			partners.append(p)
	for i in (rng.randi_range(int(f["children"][0]), int(f["children"][1])) if not partners.is_empty() else 0):
		var p: Hero = partners[rng.randi() % partners.size()]
		var mom := p if p.female else lord
		var dad := lord if p.female else p
		var age := rng.randi_range(0, maxi(0, mom.age - 17))
		_add_child(sim, dad, mom, _person(sim, lord.culture, girl(sim, lord.culture), age, lord.clan, home))


## A free adult of the other gender and the same people from another lord's house, with the
## chance partner_from_houses; else a slave, a character of no house.
static func _find_partner(sim: WorldSim, lord: Hero, home: Group) -> Hero:
	var rng := sim.rng
	if rng.randf() < float(rules()["family"]["partner_from_houses"]):
		var pool: Array[Hero] = []
		for id in sim.characters:
			var x: Hero = sim.characters[id]
			if x.noble and x.alive and x.female != lord.female and x.culture == lord.culture and x.age >= 16 \
					and absi(x.age - lord.age) <= 15 and x.spouse == 0 and not x.partner and x.owned.is_empty() \
					and x.holdings.is_empty() and x.father != lord.father and x.id != lord.id:
				pool.append(x)
		if not pool.is_empty():
			return pool[rng.randi() % pool.size()]
	var s := _person(sim, lord.culture, not lord.female, maxi(16, lord.age - rng.randi_range(-5, 15)), "", home)
	s.noble = true # her life moves on like the household's
	s.slave = true
	return s


static func _add_child(sim: WorldSim, father: Hero, mother: Hero, child: Hero) -> void:
	child.father = father.id
	child.mother = mother.id if mother != null else 0
	father.children.append(child.id)
	if mother != null:
		mother.children.append(child.id)
	Gender.own_at_birth(sim.world, father, mother, child)


## Is the child a girl? Births lean toward what the people's unpartnered adults want: each
## supra-misogynistic man wants two women, each amazonian woman two men, each unwed man or
## woman of an egalitarian clan one of the other. P(girl) = 0.5 + nudge × (women's share of
## that demand − 0.5) (gender.json "birth_nudge").
static func girl(sim: WorldSim, culture: String) -> bool:
	var want_f := 0.0
	var want_m := 0.0
	for id in sim.characters:
		var h: Hero = sim.characters[id]
		if not h.alive or not h.noble or h.culture != culture or h.age < 16 or h.spouse != 0 or h.partner or not h.owned.filter(func(o: int) -> bool: return sim.character(o) != null and sim.character(o).partner).is_empty():
			continue
		var law := Gender.law_of(sim.world, h.clan)
		match law:
			"supramisogynistic":
				if not h.female:
					want_f += 2.0
			"amazonian":
				if h.female:
					want_m += 2.0
			"egalitarian":
				if h.female:
					want_m += 1.0
				else:
					want_f += 1.0
	var share := want_f / (want_f + want_m) if want_f + want_m > 0.0 else 0.5
	var p := 0.5 + float(Gender.rules()["birth_nudge"]) * (share - 0.5)
	return sim.rng.randf() < p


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
		if not h.alive or not h.female:
			continue
		if h.age < int(l["fertile"][0]) or h.age > int(l["fertile"][1]):
			continue
		var father := _partner(sim, h)
		if father != null and sim.rng.randf() < float(l["birth_per_year"]):
			var clan := h.clan if h.owner == 0 and not h.owned.is_empty() else father.clan
			var cradle := sim.group_by_id(h.group_id)
			if cradle != null:
				_add_child(sim, father, h, _person(sim, father.culture, girl(sim, father.culture), 0, clan, cradle))


## Who fathers a woman's children: her husband; her owner, if he breeds her; or, if she owns
## men, one of those she breeds.
static func _partner(sim: WorldSim, h: Hero) -> Hero:
	var sp := sim.character(h.spouse)
	if sp != null and sp.alive:
		return sp
	var ow := sim.character(h.owner)
	if ow != null and ow.alive:
		return ow if h.bred else null
	var men: Array[Hero] = []
	for id in h.owned:
		var x := sim.character(id)
		if x != null and x.alive and x.bred:
			men.append(x)
	return men[sim.rng.randi() % men.size()] if not men.is_empty() else null


static func _death_chance(age: int, table: Array) -> float:
	var p := 0.0
	for row in table:
		if age >= int(row[0]):
			p = float(row[1])
	return p


## A noble dies. A lord's children of the favoured gender (any children among equals) share
## his lands, or fight over them: a younger child stronger than the heir contests with a
## good chance, any other with a small one. Without children, a brother or sister, else the
## spouse, else a kinsman takes all.
static func die(sim: WorldSim, h: Hero) -> void:
	h.alive = false
	var was := sim.group_by_id(h.group_id)
	sim.leave(h)
	if h.owner != 0:
		Gender.set_owner(sim.world, h, null, sim)
	if h.holdings.is_empty() and not sim.armies.has(h.id):
		if not h.owned.is_empty(): # the property of a noble with no lands goes to his heir
			var to := heir_of(sim, h)
			_pass_owned(sim, h, [to] if to != null else [])
		return
	var claim := claimants(sim, h)
	if claim.size() <= 1:
		var heir := claim[0] if not claim.is_empty() else heir_of(sim, h)
		if heir == null:
			heir = _person(sim, h.culture, Gender.favoured(Gender.law_of(sim.world, h.clan)) == "female", sim.rng.randi_range(20, 45), h.clan,
				was if was != null else sim.garrisons.get(h.holdings[0]))
		_pass_owned(sim, h, [heir])
		inherit(sim, h, heir)
		return
	succession(sim, h, claim)


## What a dead person owned goes to the heirs, dealt round them eldest first (free if there
## are none). Partners go to live with their new owner; kin stay where they are.
static func _pass_owned(sim: WorldSim, dead: Hero, heirs: Array) -> void:
	var people := dead.owned.duplicate()
	dead.owned.clear()
	var i := 0
	for id in people:
		var p := sim.character(id)
		if p == null or not p.alive:
			continue
		p.owner = 0
		if heirs.is_empty():
			continue
		var to: Hero = heirs[i % heirs.size()]
		i += 1
		if to == p:
			continue
		Gender.set_owner(sim.world, p, to)
		if p.partner:
			var where := sim.group_by_id(to.group_id)
			if where != null:
				sim.place(p, where)


## The children with a claim, eldest first: of the favoured gender if there are any.
static func claimants(sim: WorldSim, h: Hero) -> Array[Hero]:
	var kids: Array[Hero] = []
	for id in h.children:
		var c := sim.character(id)
		if c != null and c.alive:
			kids.append(c)
	kids.sort_custom(func(a: Hero, b: Hero) -> bool: return a.age > b.age)
	var fav := Gender.favoured(Gender.law_of(sim.world, h.clan))
	var picked: Array[Hero] = kids.filter(func(c: Hero) -> bool: return fav == "" or (fav == "female") == c.female)
	return picked if not picked.is_empty() else kids


## How strong a claimant is: his level, Leadership and Strength (succession "might").
static func might(c: Hero) -> float:
	var m: Dictionary = rules()["succession"]["might"]
	return c.level * float(m["level"]) + c.skill("leadership") * float(m["leadership"]) + c.attribute("strength") * float(m["strength"])


## Sharing or civil war. The eldest keeps the seat and the army; the other holdings are dealt
## round the claimants. Those who contest go to war with the heir.
static func succession(sim: WorldSim, dead: Hero, claim: Array[Hero]) -> void:
	var sc: Dictionary = rules()["succession"]
	var heir := claim[0]
	_pass_owned(sim, dead, claim) # people are inherited like the lands: dealt round
	var lands := dead.holdings.duplicate()
	inherit(sim, dead, heir) # all to the heir first: seat and army
	var shares := {}
	for c in claim:
		shares[c.id] = []
	var i := 1
	for id in lands.slice(1):
		var to: Hero = claim[i % claim.size()]
		i += 1
		if to != heir:
			shares[to.id].append(id)
	var war := false
	for c in claim.slice(1):
		for id in shares[c.id]:
			give(sim, id, c)
		var p := float(sc["contest_stronger"]) if might(c) > might(heir) else float(sc["contest_otherwise"])
		if sim.rng.randf() < p:
			war = true
			c.rivals.append(heir.id)
			heir.rivals.append(c.id)
		if not c.holdings.is_empty() and not sim.armies.has(c.id):
			make_army(sim, c, c.holdings[0], float(sc["army_share"]))
	sim.news.append(("Civil war: %s's children fight over his lands." if war else "%s's lands are shared among his children.") % dead.name)


## By the clan's gender law: the eldest child of the favoured gender, then any child (the
## eldest of either among equals); else a brother or sister; else the spouse.
static func heir_of(sim: WorldSim, h: Hero) -> Hero:
	var kids: Array[Hero] = []
	for id in h.children:
		var c := sim.character(id)
		if c != null and c.alive:
			kids.append(c)
	kids.sort_custom(func(a: Hero, b: Hero) -> bool: return a.age > b.age)
	var fav := Gender.favoured(Gender.law_of(sim.world, h.clan))
	for c in kids:
		if fav == "" or (fav == "female") == c.female:
			return c
	if not kids.is_empty():
		return kids[0]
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
	if army != null and sim.armies.has(heir.id): # the heir has his own army: the men join it
		sim.armies.erase(dead.id)
		var own: Group = sim.armies[heir.id]
		for k in army.troops:
			own.add_men(sim.units, k, int(army.troops[k]), army.gear.get(k, {}))
		own.gold += army.gold
		for p in army.household.duplicate():
			sim.place(p, own)
		sim.groups.erase(army)
		army = null
	if army != null:
		sim.armies.erase(dead.id)
		sim.place(heir, army, true)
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

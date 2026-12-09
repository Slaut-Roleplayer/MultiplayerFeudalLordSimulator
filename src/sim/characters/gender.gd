class_name Gender
extends RefCounted
## Gender laws (data/characters/gender.json, docs/gender.md). Every clan follows one:
## supra-misogynistic (women are property, a man may own as many as he likes), amazonian (the
## reverse) or egalitarian (one man, one woman). Within each culture, clans differ. Being of
## the gender a culture's clans hold low costs prestige with that culture. Every character
## has a gender (Hero.female), a culture, a gender opinion and a religion (to be decided).

const PATH := "res://data/characters/gender.json"
const LAWS := ["supramisogynistic", "amazonian", "egalitarian"]

static var _rules := {}
static var _shares := {} # culture -> {law: share of its clans}
static var _laws := {} # clan -> law, once assigned


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _rules


## Gives every clan its law: per culture, amazonian and egalitarian shares are drawn within
## their ranges, the rest supra-misogynistic.
static func assign_laws(world: WorldData, rng: RandomNumberGenerator) -> void:
	var by_culture := {}
	for id in world.clans:
		var c: Dictionary = world.clans[id]
		if not by_culture.has(c["faction"]):
			by_culture[c["faction"]] = []
		by_culture[c["faction"]].append(id)
	var s: Dictionary = rules()["shares"]
	_shares.clear()
	for culture in by_culture:
		var ids: Array = by_culture[culture]
		ids.sort()
		shuffle(ids, rng)
		var a := rng.randf_range(float(s["amazonian"][0]), float(s["amazonian"][1]))
		var e := rng.randf_range(float(s["egalitarian"][0]), float(s["egalitarian"][1]))
		var n := ids.size()
		var na := _count(n * a, rng)
		var ne := _count(n * e, rng)
		for i in n:
			var law := "amazonian" if i < na else ("egalitarian" if i < na + ne else "supramisogynistic")
			world.clans[ids[i]]["gender_law"] = law
			_laws[ids[i]] = law
		_shares[culture] = {"amazonian": float(na) / n, "egalitarian": float(ne) / n, "supramisogynistic": float(n - na - ne) / n}


## Shuffles with the given generator, so a world comes out the same from the same seed.
static func shuffle(a: Array, rng: RandomNumberGenerator) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = a[i]
		a[i] = a[j]
		a[j] = t


static func _count(x: float, rng: RandomNumberGenerator) -> int:
	return int(x) + (1 if rng.randf() < x - floorf(x) else 0)


static func law_of(world: WorldData, clan: String) -> String:
	return world.clans.get(clan, {}).get("gender_law", "egalitarian")


## A clan's law, once laws are assigned (egalitarian for no clan).
static func law(clan: String) -> String:
	return _laws.get(clan, "egalitarian")


## × a slave's price in a market of a clan of this law.
static func slave_price(law_id: String, female: bool) -> float:
	return float(rules()["slave_price"][law_id]["female" if female else "male"])


static func law_name(law: String) -> String:
	return rules()["laws"][law]["name"]


## Does this law let one gender own the other?
static func owns(law: String) -> bool:
	return bool(rules()["laws"][law]["owns"])


## The gender a law favours: "male", "female" or "".
static func favoured(law: String) -> String:
	return rules()["laws"][law]["favoured"]


static func is_favoured(law: String, female: bool) -> bool:
	var f := favoured(law)
	return f == "" or (f == "female") == female


## Share of women among the troops a clan raises (a clan of no law: egalitarian).
static func troop_women(world: WorldData, clan: String) -> float:
	return float(rules()["troops_female"][law_of(world, clan)])


## A character's own opinion: mostly his clan's law.
static func opinion_for(world: WorldData, clan: String, rng: RandomNumberGenerator) -> String:
	var law := law_of(world, clan)
	if rng.randf() < float(rules()["opinion_follows_clan"]):
		return law
	var others := LAWS.filter(func(l: String) -> bool: return l != law)
	return others[rng.randi() % others.size()]


## Share of a culture's clans following a law.
static func share(culture: String, law: String) -> float:
	return float(_shares.get(culture, {}).get(law, 0.0))


## What being a man or a woman does to prestige with a culture.
static func prestige(h: Hero, culture: String) -> int:
	var low := share(culture, "supramisogynistic") if h.female else share(culture, "amazonian")
	return int(round(float(rules()["prestige_massacre"]) * low))


## Someone changes owner (null: free); the old owner loses him or her.
static func set_owner(_world: WorldData, h: Hero, to: Hero, sim: WorldSim = null) -> void:
	if h.owner != 0 and sim != null:
		var before := sim.character(h.owner)
		if before != null:
			before.owned.erase(h.id)
	h.owner = to.id if to != null else 0
	if to != null and not h.id in to.owned:
		to.owned.append(h.id)


## A child born under an owning law, of the gender held low, belongs to the parent of the
## favoured gender: a daughter to her father, among amazonians a son to his mother.
static func own_at_birth(world: WorldData, father: Hero, mother: Hero, child: Hero) -> void:
	var law := law_of(world, child.clan)
	if not owns(law) or is_favoured(law, child.female):
		return
	var parent := father if favoured(law) == "male" else mother
	if parent != null:
		set_owner(world, child, parent)


## Under an owning law, `owner` owns `owned` (who may be bred or not); otherwise they marry.
static func unite(world: WorldData, a: Hero, b: Hero, rng: RandomNumberGenerator) -> void:
	var law := law_of(world, a.clan)
	if owns(law):
		var owner := a if is_favoured(law, a.female) else b
		var owned := b if owner == a else a
		set_owner(world, owned, owner)
		owned.partner = true
		owned.bred = rng.randf() < float(rules()["bred_share"])
	else:
		a.spouse = b.id
		b.spouse = a.id

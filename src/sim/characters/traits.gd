class_name Traits
extends RefCounted
## Character traits (data/characters/traits.json, docs/traits.md), physical and moral, like
## CK2. A trait can change a character's fertility, health and beauty. Events check traits
## (CampaignEvents: "trait", "not_trait"); traits don't reach into events. When two
## characters' relationship is weighed, shared traits help and opposite ones hurt (opinion).
## Moral traits change only through events (none do yet).

const PATH := "res://data/characters/traits.json"

static var _rules := {}
static var _by_id := {}


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		for t in _rules["traits"]:
			_by_id[t["id"]] = t
	return _rules


static func trait_of(id: String) -> Dictionary:
	rules()
	return _by_id.get(id, {})


static func trait_name(id: String) -> String:
	return trait_of(id).get("name", id)


## The traits someone is born with: about count_mean of them (Poisson: none to many),
## physical or moral by physical_share, by weight, never two of a group or a pair.
static func roll(rng: RandomNumberGenerator) -> Array[String]:
	var r := rules()
	var n := _poisson(float(r["count_mean"]), rng)
	var out: Array[String] = []
	for i in n:
		var kind := "physical" if rng.randf() < float(r["physical_share"]) else "moral"
		var pool := []
		var total := 0.0
		for t in r["traits"]:
			if t["kind"] == kind and can_take(out, t["id"]):
				pool.append(t)
				total += float(t["weight"])
		if pool.is_empty():
			continue
		var x := rng.randf() * total
		for t in pool:
			x -= float(t["weight"])
			if x <= 0.0:
				out.append(t["id"])
				break
	return out


static func _poisson(mean: float, rng: RandomNumberGenerator) -> int:
	var l := exp(-mean)
	var k := 0
	var p := 1.0
	while true:
		p *= rng.randf()
		if p <= l:
			return k
		k += 1
	return k


## Not already held, not the opposite of one held, not a second of the same group.
static func can_take(held: Array[String], id: String) -> bool:
	if id in held:
		return false
	var t := trait_of(id)
	for h in held:
		var o := trait_of(h)
		if t.get("opposite", "") == h or (t.has("group") and o.get("group", "") == t["group"]):
			return false
	return true


static func has(h: Hero, id: String) -> bool:
	return id in h.traits


## × the chance of having a child.
static func fertility(h: Hero) -> float:
	var f := 1.0
	for id in h.traits:
		f *= float(trait_of(id).get("fertility", 1.0))
	return f


## × the chance of dying in a year.
static func health(h: Hero) -> float:
	var f := 1.0
	for id in h.traits:
		f *= float(trait_of(id).get("health", 1.0))
	return f


static func beauty(h: Hero) -> int:
	var b := 0
	for id in h.traits:
		b += int(trait_of(id).get("beauty", 0))
	return b


## What `a` and `b` think of each other for their traits: shared ones help, opposite ones hurt.
static func opinion(a: Hero, b: Hero) -> int:
	var o: Dictionary = rules()["opinion"]
	var v := 0
	for id in a.traits:
		if id in b.traits:
			v += int(o["shared"])
		elif trait_of(id).get("opposite", "") in b.traits:
			v += int(o["opposite"])
	return v


static func describe(h: Hero) -> String:
	var names := PackedStringArray()
	for id in h.traits:
		names.append(trait_name(id))
	return ", ".join(names) if not names.is_empty() else "nothing remarkable"

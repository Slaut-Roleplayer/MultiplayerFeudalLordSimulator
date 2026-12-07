class_name UnitDB
extends RefCounted
## Equipment, generic troop types and name lists, from data/units.

const DIR := "res://data/units/"

var items := {} # id -> item dict
var units := {} # id -> unit dict
var names := {} # culture -> {m: [...], f: [...]}
var by_culture := {} # culture -> [unit ids], tier order


static func load_default() -> UnitDB:
	var u := UnitDB.new()
	u._load()
	return u


func _load() -> void:
	for it in EconomyDB._json(DIR + "items.json")["items"]:
		items[it["id"]] = it
	for un in EconomyDB._json(DIR + "units.json")["units"]:
		units[un["id"]] = un
		var c: String = un["culture"]
		if not by_culture.has(c):
			by_culture[c] = []
		by_culture[c].append(un["id"])
	names = EconomyDB._json(DIR + "names.json")["names"]


func unit(id: String) -> Dictionary:
	return units.get(id, {})


func item(id: String) -> Dictionary:
	return items.get(id, {})


func wage(id: String) -> float:
	return float(units.get(id, {}).get("wage", 1))


## Combat strength of one soldier: base stats plus gear. A rough number for
## autoresolve and for AI parties judging each other.
func strength(id: String) -> float:
	var u := unit(id)
	if u.is_empty():
		return 1.0
	var atk := float(u["atk"])
	var def := float(u["def"])
	for g in u.get("gear", []):
		var it := item(g)
		atk += float(it.get("dmg", 0)) * 0.3
		def += float(it.get("arm", 0)) * 0.5
	var s := (atk + def) * float(u["hp"]) / 100.0
	if u.get("mounted", false):
		s *= 1.3
	return s


## The recruit of a people (tier 1), or a generic one.
func recruit_of(culture: String) -> String:
	for id in by_culture.get(culture, []):
		if int(units[id]["tier"]) == 1:
			return id
	return "caravan_guard"


func random_name(rng: RandomNumberGenerator, culture: String, female: bool) -> String:
	var lists: Dictionary = names.get(culture, names.get("torc"))
	var pool: Array = lists["f" if female else "m"]
	return pool[rng.randi_range(0, pool.size() - 1)]

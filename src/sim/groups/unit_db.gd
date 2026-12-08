class_name UnitDB
extends RefCounted
## Soldiers, equipment and name lists, from data/units.
##
## A unit is a type and a rank, written "type/rank", e.g. "spearman/novice" or
## "mounted_archer/veteran". Types: fighter, spearman, archer, and their mounted variants.
## Ranks come with experience and never change equipment. Equipment belongs to the group
## (Group.items); each type uses the best weapons of its kind (fighters melee, spearmen
## polearms, archers ranged) and everyone the best armour (Group.equipment()).
##
## Weapons and armour are items written kind/form/material/quality, e.g. "polearm/spear/2/1",
## a standard bronze spear (data/units/equipment.json). The horse is a plain item.

const DIR := "res://data/units/"
const TYPES := ["fighter", "spearman", "archer"]
const WEAPONS := ["melee", "polearm", "ranged"]
const ARMOUR := ["light", "heavy"]
const MATERIALS := 5
const QUALITIES := 4

var items := {} # plain item id -> item dict
var names := {} # culture -> {m: [...], f: [...]}
var rules := {} # troops.json
var equipment := {} # equipment.json
var ranks: Array[String] = [] # lowest first
var _parsed := {}


static func load_default() -> UnitDB:
	var u := UnitDB.new()
	u._load()
	return u


func _load() -> void:
	for it in EconomyDB._json(DIR + "items.json")["items"]:
		items[it["id"]] = it
	rules = EconomyDB._json(DIR + "troops.json")
	equipment = EconomyDB._json(DIR + "equipment.json")
	for r in rules["ranks"]:
		ranks.append(r["id"])
	names = EconomyDB._json(DIR + "names.json")["names"]


# --- items ---------------------------------------------------------------------------

static func item_key(kind: String, form: String, material: int, quality: int) -> String:
	return "%s/%s/%d/%d" % [kind, form, material, quality]


## A composed piece (kind/form/material/quality) or a plain item id, described:
## {kind, form, material, quality, slot, name, power, price}. {} if unknown.
func item_info(id: String) -> Dictionary:
	if items.has(id):
		var it: Dictionary = items[id]
		return {"kind": it["slot"], "slot": it["slot"], "name": it["name"],
			"power": float(it.get("arm", 0)), "price": float(it.get("value", 0))}
	var p := id.split("/")
	if p.size() != 4 or not equipment["kinds"].has(p[0]):
		return {}
	var k: Dictionary = equipment["kinds"][p[0]]
	var m := clampi(int(p[2]), 0, MATERIALS - 1)
	var q := clampi(int(p[3]), 0, QUALITIES - 1)
	var mat: Dictionary = k["materials"][m]
	var qual: Dictionary = equipment["qualities"][q]
	var nm: String = "%s %s" % [qual["name"], mat["name"]]
	if p[0] in WEAPONS:
		nm += " " + p[1]
	return {"kind": p[0], "form": p[1], "material": m, "quality": q, "slot": k["slot"], "name": nm,
		"power": float(mat["power"]) + float(qual["power"]),
		"price": float(mat["price"]) * float(qual["price"])}


func item_name(id: String) -> String:
	return item_info(id).get("name", id)


func item_kind(id: String) -> String:
	return item_info(id).get("kind", "")


func item_power(id: String) -> float:
	return float(item_info(id).get("power", 0.0))


## The form of a weapon kind (one each for now: equipment.json).
func weapon_form(kind: String) -> String:
	return equipment["kinds"][kind]["forms"].keys()[0]


func cultures() -> Array:
	return rules["cultures"].keys()


func horse() -> String:
	return rules["mounted"]["item"]


# --- unit keys -----------------------------------------------------------------------

static func make_key(type: String, mounted: bool, rank: String) -> String:
	return "%s%s/%s" % ["mounted_" if mounted else "", type, rank]


## {type, mounted, rank (index)}; {} if not a unit key.
func unit(key: String) -> Dictionary:
	if _parsed.has(key):
		return _parsed[key]
	var p := key.split("/")
	if p.size() != 2 or not p[1] in ranks:
		return {}
	var mounted := p[0].begins_with("mounted_")
	var t := p[0].trim_prefix("mounted_")
	if not t in TYPES:
		return {}
	var u := {"type": t, "mounted": mounted, "rank": ranks.find(p[1])}
	_parsed[key] = u
	return u


func is_unit(key: String) -> bool:
	return not unit(key).is_empty()


## The weapon kind a unit's type uses.
func weapon_kind(key: String) -> String:
	return rules["types"][unit(key)["type"]]["weapon"]


## The same soldier one rank up, or "" at the top. Equipment is not part of the key.
func promoted(key: String) -> String:
	var u := unit(key)
	if u.is_empty() or u["rank"] + 1 >= ranks.size():
		return ""
	return make_key(u["type"], u["mounted"], ranks[u["rank"] + 1])


## The same soldier on a horse, or off it.
func with_horse(key: String, mounted: bool) -> String:
	var u := unit(key)
	return make_key(u["type"], mounted, ranks[u["rank"]])


## Experience a soldier needs to go from rank `r` to the next.
func xp_to_next(r: int) -> float:
	if r + 1 >= ranks.size():
		return INF
	return float(rules["ranks"][r + 1]["xp"]) - float(rules["ranks"][r]["xp"])


func name(key: String, plural := false) -> String:
	var u := unit(key)
	if u.is_empty():
		return key
	var t: Dictionary = rules["types"][u["type"]]
	return "%s %s%s" % [rules["ranks"][u["rank"]]["name"], "mounted " if u["mounted"] else "", t["plural"] if plural else t["name"]]


func hp(key: String) -> int:
	var u := unit(key)
	if u.is_empty():
		return 60
	return int(rules["base"]["hp"]) + int(rules["ranks"][u["rank"]]["hp"])


## Combat strength of one soldier with the given weapon and armour ("" for none), a rough
## number for autoresolve and for AI parties judging each other: (attack + defence) × hit
## points, scaled by rank and horse.
func strength(key: String, weapon := "", armour := "") -> float:
	var u := unit(key)
	if u.is_empty():
		return 1.0
	var t: Dictionary = rules["types"][u["type"]]
	var atk := float(rules["base"]["atk"]) + float(t["atk"]) + item_power(weapon)
	var def := float(rules["base"]["def"]) + float(t["def"]) + item_power(armour)
	var s := maxf(1.0, atk + def) * hp(key) / 100.0 * float(rules["ranks"][u["rank"]]["power"])
	if u["mounted"]:
		s *= float(rules["mounted"]["power"])
	return s


## Silver per day, by rank; mounted men cost more.
func wage(key: String) -> float:
	var u := unit(key)
	if u.is_empty():
		return 1.0
	var w := float(rules["base"]["wage"]) * float(rules["ranks"][u["rank"]]["wage"])
	if u["mounted"]:
		w *= float(rules["mounted"]["wage"])
	return snappedf(w, 0.1)


## How fast this soldier lets a group travel the map, relative to a walker.
func speed_factor(key: String) -> float:
	var u := unit(key)
	if u.is_empty():
		return 1.0
	return float(rules["mounted"]["speed"]) if u["mounted"] else 1.0


# --- raising groups ------------------------------------------------------------------

## Raises `n` soldiers of a people from a template (troops.json "templates") into a group:
## the men, and for each one weapon of his type, one armour and a horse if mounted, all in
## the default gear (troops.json "default_gear").
func raise_into(g: Group, rng: RandomNumberGenerator, culture: String, template: String, n: int) -> void:
	var c: Dictionary = rules["cultures"].get(culture, rules["cultures"]["torc"])
	var t: Dictionary = rules["templates"][template]
	var m := int(rules["default_gear"]["material"])
	var q := int(rules["default_gear"]["quality"])
	var mix: Dictionary = t["mix"]
	var total := 0.0
	for k in mix:
		total += float(mix[k])
	for i in n:
		var x := rng.randf() * total
		var pick: String = mix.keys()[0]
		for k in mix:
			x -= float(mix[k])
			if x <= 0.0:
				pick = k
				break
		var p := pick.split("/") # type/armour/mount
		var mounted := (p[2] == "mounted" or rng.randf() < float(c.get("mounted_share", 0.0))) and bool(c["can_mount"])
		var armour := p[1] if p[1] == "light" or bool(c["can_heavy"]) else "light"
		var wk: String = rules["types"][p[0]]["weapon"]
		g.add_troops(make_key(p[0], mounted, t["rank"]), 1)
		g.add_item(item_key(wk, weapon_form(wk), m, q), 1)
		g.add_item(item_key(armour, "armour", m, q), 1)
		if mounted:
			g.add_item(horse(), 1)


func random_name(rng: RandomNumberGenerator, culture: String, female: bool) -> String:
	var lists: Dictionary = names.get(culture, names.get("torc"))
	var pool: Array = lists["f" if female else "m"]
	return pool[rng.randi_range(0, pool.size() - 1)]

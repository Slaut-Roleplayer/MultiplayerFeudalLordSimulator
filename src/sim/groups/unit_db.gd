class_name UnitDB
extends RefCounted
## Generic soldiers, their equipment and name lists, from data/units.
##
## A unit is not an entry in a list but a combination, written as a key:
##     culture/weapon/weapon material/weapon quality/shield/armour/armour material/armour quality/mount/experience
##     e.g. "irami/polearm/2/1/shield/heavy/3/1/mounted/novice"
## weapon: polearm, melee or ranged; materials 0-4 (bone, wood or stone; copper; bronze; iron;
## steel); qualities 0-3 (crude, standard, good, exceptional); shield or noshield; light or
## heavy armour; foot or mounted; experience novice to elite. The name ("novice Irami mounted
## heavy spearman"), stats, wage, speed and gear all follow from it.
##
## Weapons and armour are items written kind/form/material/quality, e.g. "polearm/spear/2/1",
## a standard bronze spear (data/units/equipment.json). Shields and mounts are plain items
## (data/units/items.json).

const DIR := "res://data/units/"
const WEAPONS := ["polearm", "melee", "ranged"]
const MATERIALS := 5
const QUALITIES := 4

var items := {} # shield and mount id -> item dict
var names := {} # culture -> {m: [...], f: [...]}
var rules := {} # troops.json
var equipment := {} # equipment.json
var levels: Array[String] = [] # experience ids, lowest first
var _parsed := {} # key -> parsed dict, cached


static func load_default() -> UnitDB:
	var u := UnitDB.new()
	u._load()
	return u


func _load() -> void:
	for it in EconomyDB._json(DIR + "items.json")["items"]:
		items[it["id"]] = it
	rules = EconomyDB._json(DIR + "troops.json")
	equipment = EconomyDB._json(DIR + "equipment.json")
	for e in rules["experience"]:
		levels.append(e["id"])
	names = EconomyDB._json(DIR + "names.json")["names"]


# --- weapons and armour ------------------------------------------------------------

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
	var form := p[1]
	var f: Dictionary = k["forms"].get(form, {})
	if m == 0 and f.has("first"): # no stone swords: a club
		form = f["first"]
		f = k["forms"].get(form, {})
	var mat: Dictionary = k["materials"][m]
	var qual: Dictionary = equipment["qualities"][q]
	var mat_name: String = f["materials"][m] if f.has("materials") else mat["name"]
	var nm: String = "%s %s" % [qual["name"], mat_name]
	if p[0] in WEAPONS:
		nm += " " + form.replace("-", " ")
	return {"kind": p[0], "form": form, "material": m, "quality": q, "slot": k["slot"], "name": nm,
		"noun": f.get("noun", ""),
		"power": float(mat["power"]) + float(qual["power"]),
		"price": float(mat["price"]) * float(qual["price"])}


func item_name(id: String) -> String:
	return item_info(id).get("name", id)


## Kept for callers that look up plain items.
func item(id: String) -> Dictionary:
	return items.get(id, {})


func cultures() -> Array:
	return rules["cultures"].keys()


# --- unit keys -----------------------------------------------------------------------

static func make_key(culture: String, weapon: String, wm: int, wq: int, shield: bool, heavy: bool,
		am: int, aq: int, mounted: bool, level: String) -> String:
	return "%s/%s/%d/%d/%s/%s/%d/%d/%s/%s" % [culture, weapon, wm, wq, "shield" if shield else "noshield",
		"heavy" if heavy else "light", am, aq, "mounted" if mounted else "foot", level]


## The parts of a unit key; {} if it isn't one.
func unit(key: String) -> Dictionary:
	if _parsed.has(key):
		return _parsed[key]
	var p := key.split("/")
	if p.size() != 10 or not rules["cultures"].has(p[0]) or not p[1] in WEAPONS or not p[9] in levels:
		return {}
	var u := {"culture": p[0], "weapon": p[1], "wm": int(p[2]), "wq": int(p[3]), "shield": p[4] == "shield",
		"heavy": p[5] == "heavy", "am": int(p[6]), "aq": int(p[7]), "mounted": p[8] == "mounted",
		"level": levels.find(p[9])}
	if u["wm"] < 0 or u["wm"] >= MATERIALS or u["am"] < 0 or u["am"] >= MATERIALS \
			or u["wq"] < 0 or u["wq"] >= QUALITIES or u["aq"] < 0 or u["aq"] >= QUALITIES:
		return {}
	_parsed[key] = u
	return u


func is_unit(key: String) -> bool:
	return not unit(key).is_empty()


func _key_of(u: Dictionary) -> String:
	return make_key(u["culture"], u["weapon"], u["wm"], u["wq"], u["shield"], u["heavy"], u["am"], u["aq"], u["mounted"], levels[u["level"]])


## The same soldier one experience level up (same gear), or "" at the top.
func promoted(key: String) -> String:
	var u := unit(key)
	if u.is_empty() or u["level"] + 1 >= levels.size():
		return ""
	var v := u.duplicate()
	v["level"] += 1
	return _key_of(v)


## The same soldier with other gear: any of weapon/wm/wq/shield/heavy/am/aq/mounted changed.
## Lighter is not worse: heavy armour protects more but slows the band and costs upkeep.
func regeared(key: String, changes: Dictionary) -> String:
	var u := unit(key)
	if u.is_empty():
		return ""
	var v := u.duplicate()
	for k in changes:
		v[k] = changes[k]
	return _key_of(v)


## Silver to change one soldier's gear from `from` to `to`: the new pieces, at full price.
func regear_cost(from: String, to: String) -> float:
	var have := gear(from)
	var cost := 0.0
	for it in gear(to):
		if not it in have:
			cost += float(item_info(it).get("price", 0.0))
	return cost


## Experience a soldier needs to go from level `lv` to the next.
func xp_to_next(lv: int) -> float:
	if lv + 1 >= levels.size():
		return INF
	return float(rules["experience"][lv + 1]["xp"]) - float(rules["experience"][lv]["xp"])


# --- what a key means ----------------------------------------------------------------

## What a people carries for a weapon kind, with or without a shield.
func weapon_form(culture: String, weapon: String, shield: bool) -> String:
	var forms: Dictionary = rules["cultures"][culture]["forms"]
	return forms.get(weapon if shield else weapon + "-noshield", forms[weapon])


func weapon_item(key: String) -> String:
	var u := unit(key)
	return item_key(u["weapon"], weapon_form(u["culture"], u["weapon"], u["shield"]), u["wm"], u["wq"])


func armour_item(key: String) -> String:
	var u := unit(key)
	return item_key("heavy" if u["heavy"] else "light", "armour", u["am"], u["aq"])


func shield_item(key: String) -> String:
	var u := unit(key)
	if not u["shield"]:
		return ""
	var sh: Array = rules["cultures"][u["culture"]]["shield"]
	return sh[1 if u["level"] >= 3 else 0]


func mount_item(key: String) -> String:
	var u := unit(key)
	if not u["mounted"]:
		return ""
	var mo: Array = rules["cultures"][u["culture"]]["mount"]
	return mo[1 if u["level"] >= 3 else 0]


func name(key: String, plural := false) -> String:
	var u := unit(key)
	if u.is_empty():
		return key
	var c: Dictionary = rules["cultures"][u["culture"]]
	var noun_key: String = u["weapon"] + ("+shield" if u["shield"] else "")
	var noun: String = c["nouns"].get(noun_key, item_info(weapon_item(key)).get("noun", "soldier"))
	if plural:
		noun = noun.substr(0, noun.length() - 3) + "men" if noun.ends_with("man") else noun + "s"
	var parts := [rules["experience"][u["level"]]["name"], c["adjective"]]
	if u["mounted"]:
		parts.append("mounted")
	parts.append("heavy" if u["heavy"] else "light")
	parts.append(noun)
	return " ".join(parts)


func hp(key: String) -> int:
	var u := unit(key)
	if u.is_empty():
		return 60
	return int(rules["base"]["hp"]) + int(rules["experience"][u["level"]]["hp"])


## Combat strength of one soldier, a rough number for autoresolve and for AI parties judging
## each other: (attack + defence) × hit points, scaled by experience and horse. Weapon power
## is attack, armour and shield are defence.
func strength(key: String) -> float:
	var u := unit(key)
	if u.is_empty():
		return 1.0
	var w: Dictionary = rules["weapon"][u["weapon"]]
	var atk := float(rules["base"]["atk"]) + float(w["atk"]) + float(item_info(weapon_item(key))["power"])
	var def := float(rules["base"]["def"]) + float(w["def"]) + float(item_info(armour_item(key))["power"])
	if u["shield"]:
		def += float(item_info(shield_item(key))["power"]) * 0.6
	if u["mounted"]:
		def += float(item_info(mount_item(key))["power"]) * 0.5
	var s := (atk + def) * hp(key) / 100.0 * float(rules["experience"][u["level"]]["power"])
	if u["mounted"]:
		s *= float(rules["mounted"]["power"])
	return s


## Silver per day: experience and horses cost, heavy armour a little upkeep. Gear is bought
## once (gear_value), not paid in wages.
func wage(key: String) -> float:
	var u := unit(key)
	if u.is_empty():
		return 1.0
	var w := float(rules["base"]["wage"]) * float(rules["experience"][u["level"]]["wage"])
	w *= float(rules["armour"]["heavy" if u["heavy"] else "light"]["wage"])
	if u["mounted"]:
		w *= float(rules["mounted"]["wage"])
	return snappedf(w, 0.1)


## How fast this soldier lets a group travel the map, relative to a lightly armed walker.
func speed_factor(key: String) -> float:
	var u := unit(key)
	if u.is_empty():
		return 1.0
	var f := float(rules["armour"]["heavy" if u["heavy"] else "light"]["speed"])
	if u["mounted"]:
		f *= float(rules["mounted"]["speed"])
	return f


## Everything one such soldier carries: weapon, sidearm for archers, armour, shield, mount.
func gear(key: String) -> Array[String]:
	var out: Array[String] = []
	var u := unit(key)
	if u.is_empty():
		return out
	out.append(weapon_item(key))
	if u["weapon"] == "ranged":
		var side := weapon_form(u["culture"], "melee", false)
		out.append(item_key("melee", side, maxi(0, u["wm"] - 1), 0)) # a plain sidearm
	out.append(armour_item(key))
	if u["shield"]:
		out.append(shield_item(key))
	if u["mounted"]:
		out.append(mount_item(key))
	return out


## Silver to equip one such soldier from scratch.
func gear_value(key: String) -> float:
	var v := 0.0
	for it in gear(key):
		v += float(item_info(it).get("price", 0.0))
	return v


# --- raising groups ------------------------------------------------------------------

## `n` soldiers of a people from a template (troops.json "templates"): unit key -> count.
## Their gear's material and quality follow their experience and their people's materials.
func raise(rng: RandomNumberGenerator, culture: String, template: String, n: int) -> Dictionary:
	var out := {}
	if not rules["cultures"].has(culture):
		culture = "torc"
	var c: Dictionary = rules["cultures"][culture]
	var t: Dictionary = rules["templates"][template]
	var gx: Dictionary = rules["gear_by_experience"][t["xp"]]
	var mat: int = c["materials"][int(gx["material"])]
	var qr: Array = gx["quality"]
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
		var p := pick.split("/")
		var mounted := p[3] == "mounted" or (rng.randf() < float(c.get("mounted_share", 0.0)))
		mounted = mounted and bool(c["can_mount"])
		var heavy := p[2] == "heavy" and bool(c["can_heavy"])
		var wq := rng.randi_range(int(qr[0]), int(qr[1]))
		var aq := rng.randi_range(int(qr[0]), int(qr[1]))
		# armour lags a tier behind weapons for poorer soldiers
		var am := mat if t["xp"] in ["veteran", "elite"] else maxi(0, mat - 1)
		var key := make_key(culture, p[0], mat, wq, p[1] == "shield", heavy, am, aq, mounted, t["xp"])
		out[key] = int(out.get(key, 0)) + 1
	return out


## The common foot soldier of a people, as raised first.
func recruit_of(culture: String) -> String:
	if not rules["cultures"].has(culture):
		culture = "torc"
	var m: int = rules["cultures"][culture]["materials"][0]
	return make_key(culture, "polearm", m, 0, true, false, maxi(0, m - 1), 0, false, "novice")


func random_name(rng: RandomNumberGenerator, culture: String, female: bool) -> String:
	var lists: Dictionary = names.get(culture, names.get("torc"))
	var pool: Array = lists["f" if female else "m"]
	return pool[rng.randi_range(0, pool.size() - 1)]

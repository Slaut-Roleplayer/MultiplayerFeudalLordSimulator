class_name UnitDB
extends RefCounted
## Generic soldiers, equipment and name lists, from data/units.
##
## A unit is not an entry in a list but a combination, written as a key:
##     culture/weapon/shield/armour/mount/experience
##     e.g. "irami/polearm/noshield/heavy/mounted/novice"
## weapon: polearm, melee or ranged; shield: shield or noshield; armour: light or heavy;
## mount: foot or mounted; experience: novice, trained, seasoned, veteran, elite.
## Name ("novice Irami mounted heavy pikeman"), stats, wage, map speed and gear all follow
## from it (data/units/troops.json).

const DIR := "res://data/units/"
const WEAPONS := ["polearm", "melee", "ranged"]

var items := {} # id -> item dict
var names := {} # culture -> {m: [...], f: [...]}
var rules := {} # troops.json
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
	for e in rules["experience"]:
		levels.append(e["id"])
	names = EconomyDB._json(DIR + "names.json")["names"]


func item(id: String) -> Dictionary:
	return items.get(id, {})


func cultures() -> Array:
	return rules["cultures"].keys()


# --- keys ----------------------------------------------------------------------------

static func make_key(culture: String, weapon: String, shield: bool, heavy: bool, mounted: bool, level: String) -> String:
	return "%s/%s/%s/%s/%s/%s" % [culture, weapon, "shield" if shield else "noshield",
		"heavy" if heavy else "light", "mounted" if mounted else "foot", level]


## The parts of a unit key; {} if it isn't one.
func unit(key: String) -> Dictionary:
	if _parsed.has(key):
		return _parsed[key]
	var p := key.split("/")
	if p.size() != 6 or not rules["cultures"].has(p[0]) or not p[1] in WEAPONS or not p[5] in levels:
		return {}
	var u := {"culture": p[0], "weapon": p[1], "shield": p[2] == "shield", "heavy": p[3] == "heavy",
		"mounted": p[4] == "mounted", "level": levels.find(p[5])}
	_parsed[key] = u
	return u


func is_unit(key: String) -> bool:
	return not unit(key).is_empty()


## The same soldier one experience level up, or "" at the top.
func promoted(key: String) -> String:
	var u := unit(key)
	if u.is_empty() or u["level"] + 1 >= levels.size():
		return ""
	return make_key(u["culture"], u["weapon"], u["shield"], u["heavy"], u["mounted"], levels[u["level"] + 1])


## Experience a soldier needs to go from level `lv` to the next.
func xp_to_next(lv: int) -> float:
	if lv + 1 >= levels.size():
		return INF
	return float(rules["experience"][lv + 1]["xp"]) - float(rules["experience"][lv]["xp"])


# --- what a key means ----------------------------------------------------------------

func name(key: String, plural := false) -> String:
	var u := unit(key)
	if u.is_empty():
		return key
	var c: Dictionary = rules["cultures"][u["culture"]]
	var noun_key: String = u["weapon"] + ("+shield" if u["shield"] else "")
	var noun: String = c["nouns"].get(noun_key, c["nouns"].get(u["weapon"], rules["nouns"][noun_key]))
	if plural:
		noun = noun.replace("man", "men") if noun.ends_with("man") else noun + "s"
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


## Combat strength of one soldier, a rough number for autoresolve and for AI parties
## judging each other: (attack + defence) × hit points, scaled by experience and horse.
func strength(key: String) -> float:
	var u := unit(key)
	if u.is_empty():
		return 1.0
	var w: Dictionary = rules["weapon"][u["weapon"]]
	var atk := float(rules["base"]["atk"]) + float(w["atk"])
	var def := float(rules["base"]["def"]) + float(w["def"]) + float(rules["armour"]["heavy" if u["heavy"] else "light"]["def"])
	if u["shield"]:
		def += float(rules["shield"]["def"])
	var s := (atk + def) * hp(key) / 100.0 * float(rules["experience"][u["level"]]["power"])
	if u["mounted"]:
		s *= float(rules["mounted"]["power"])
	return s


## Silver per day.
func wage(key: String) -> float:
	var u := unit(key)
	if u.is_empty():
		return 1.0
	var w := float(rules["base"]["wage"]) * float(rules["experience"][u["level"]]["wage"])
	w *= float(rules["armour"]["heavy" if u["heavy"] else "light"]["wage"])
	if u["shield"]:
		w *= float(rules["shield"]["wage"])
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


## The items this soldier carries, from his people's gear table: plain kit at first, the
## better kit from seasoned on.
func gear(key: String) -> Array[String]:
	var out: Array[String] = []
	var u := unit(key)
	if u.is_empty():
		return out
	var g: Dictionary = rules["cultures"][u["culture"]]["gear"]
	var q := 1 if u["level"] >= 2 else 0
	var weapon_list: Array = g[u["weapon"]]
	if u["mounted"] and u["weapon"] == "polearm":
		out.append(g["mounted_polearm"])
	else:
		out.append(weapon_list[q])
	if u["weapon"] == "ranged":
		out.append(g["melee"][0]) # a sidearm
	if u["shield"]:
		out.append(g["shield"][q])
	if u["heavy"]:
		out.append(g["heavy"][q])
		out.append(g["helmet"])
	else:
		out.append(g["light"][q])
	if u["mounted"]:
		out.append(g["mount"][q])
	return out


## Silver to equip one such soldier from scratch.
func gear_value(key: String) -> float:
	var v := 0.0
	for it in gear(key):
		v += float(item(it).get("value", 0))
	return v


# --- raising groups ------------------------------------------------------------------

## `n` soldiers of a people from a template (troops.json "templates"): unit key -> count.
func raise(rng: RandomNumberGenerator, culture: String, template: String, n: int) -> Dictionary:
	var out := {}
	if not rules["cultures"].has(culture):
		culture = "torc"
	var c: Dictionary = rules["cultures"][culture]
	var t: Dictionary = rules["templates"][template]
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
		var key := make_key(culture, p[0], p[1] == "shield", heavy, mounted, t["xp"])
		out[key] = int(out.get(key, 0)) + 1
	return out


## The common foot soldier of a people, as raised first.
func recruit_of(culture: String) -> String:
	return make_key(culture if rules["cultures"].has(culture) else "torc", "polearm", true, false, false, "novice")


func random_name(rng: RandomNumberGenerator, culture: String, female: bool) -> String:
	var lists: Dictionary = names.get(culture, names.get("torc"))
	var pool: Array = lists["f" if female else "m"]
	return pool[rng.randi_range(0, pool.size() - 1)]

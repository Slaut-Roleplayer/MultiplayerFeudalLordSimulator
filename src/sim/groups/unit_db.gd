class_name UnitDB
extends RefCounted
## Soldiers, equipment and name lists, from data/units.
##
## A unit is a people, a type, shield or not, and a rank, written
## "culture/type/shield/rank", e.g. "irami/mounted_spearman/shield/novice". Types: fighter,
## spearman, archer, and their mounted variants. Ranks come with experience and never change
## equipment. Each stack of a group holds its own equipment (Group.gear) and uses the best of
## it: weapons of its type's kind (fighters melee, spearmen polearms, archers ranged), armour,
## shields if shielded, horses if mounted.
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
	if not _info.has(id):
		_info[id] = _item_info(id)
	return _info[id]


var _info := {} # item id -> item_info(), cleared when a base price changes


func _item_info(id: String) -> Dictionary:
	if is_horse(id):
		var q := clampi(int(id.split("/")[1]), 0, QUALITIES - 1)
		var hq: Dictionary = equipment["qualities"][q]
		return {"kind": "horse", "form": "horse", "material": 0, "quality": q, "slot": "mount",
			"name": equipment["horses"]["names"][q], "power": float(hq["power"]),
			"price": float(horse_base_price) * float(hq["price"])}
	if is_clothes(id):
		var cq := clampi(int(id.split("/")[1]), 0, QUALITIES - 1)
		return {"kind": "clothes", "form": "clothes", "material": 0, "quality": cq, "slot": "clothes",
			"name": equipment["clothes"]["names"][cq], "power": 0.0,
			"price": float(cloth_base_price) * float(equipment["clothes"]["price_factor"]) * float(equipment["qualities"][cq]["price"])}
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


## The item's icon (assets/icons, built by tools/icons/build_icons.py), or null.
func icon(id: String) -> Texture2D:
	if _icons.has(id):
		return _icons[id]
	var path := ""
	if is_horse(id):
		path = "res://assets/icons/horse.png"
	elif id == shield():
		path = "res://assets/icons/shield.png"
	else:
		var info := item_info(id)
		if not info.is_empty():
			path = "res://assets/icons/%s_%s_%d.png" % [info["kind"], info["form"], info["material"]]
	var tex: Texture2D = load(path) if path != "" and ResourceLoader.exists(path) else null
	_icons[id] = tex
	return tex


var _icons := {}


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


## A horse of a quality (0 nag, 1 riding horse, 2 fine horse, 3 warhorse).
static func horse(quality := 1) -> String:
	return "horse/%d" % quality


static func is_horse(id: String) -> bool:
	return id.begins_with("horse/")


## A horse one quality lower, or the same nag.
static func worse_horse(id: String) -> String:
	return horse(maxi(0, int(id.split("/")[1]) - 1))


## Clothes of a quality (0 homespun .. 3 rich robes), worn by characters.
static func clothes(quality := 1) -> String:
	return "clothes/%d" % quality


static func is_clothes(id: String) -> bool:
	return id.begins_with("clothes/")


var cloth_base_price := 20.0: # the "cloth" good's base price, set by whoever has the economy
	set(v):
		cloth_base_price = v
		_info.clear()
var horse_base_price := 120.0: # the "horses" good's base price, set by whoever has the economy
	set(v):
		horse_base_price = v
		_info.clear()


func shield() -> String:
	return rules["shield"]["item"]


# --- unit keys -----------------------------------------------------------------------

## culture/[mounted_]type/shield|noshield/rank, and "/f" for women.
static func make_key(culture: String, type: String, mounted: bool, shield: bool, rank: String, female := false) -> String:
	return "%s/%s%s/%s/%s%s" % [culture, "mounted_" if mounted else "", type, "shield" if shield else "noshield", rank, "/f" if female else ""]


## {culture, type, mounted, shield, rank (index), female}; {} if not a unit key.
func unit(key: String) -> Dictionary:
	if _parsed.has(key):
		return _parsed[key]
	var p := key.split("/")
	var female := p.size() == 5 and p[4] == "f"
	if (p.size() != 4 and not female) or not rules["cultures"].has(p[0]) or not p[3] in ranks or not p[2] in ["shield", "noshield"]:
		return {}
	var mounted := p[1].begins_with("mounted_")
	var t := p[1].trim_prefix("mounted_")
	if not t in TYPES:
		return {}
	var u := {"culture": p[0], "type": t, "mounted": mounted, "shield": p[2] == "shield", "rank": ranks.find(p[3]), "female": female}
	_parsed[key] = u
	return u


func is_unit(key: String) -> bool:
	return not unit(key).is_empty()


func _key_of(u: Dictionary) -> String:
	return make_key(u["culture"], u["type"], u["mounted"], u["shield"], ranks[u["rank"]], u["female"])


## The weapon kind a unit's type uses.
func weapon_kind(key: String) -> String:
	return rules["types"][unit(key)["type"]]["weapon"]


## Which slot an item fills for this unit ("weapon", "armour", "shield", "mount"), or ""
## if this unit has no use for it.
func slot_for(key: String, item_id: String) -> String:
	var u := unit(key)
	var kind := item_kind(item_id)
	if kind == weapon_kind(key):
		return "weapon"
	if kind in ARMOUR:
		return "armour"
	if item_id == shield() and u["shield"]:
		return "shield"
	if is_horse(item_id) and u["mounted"]:
		return "mount"
	return ""


## The same soldier one rank up, or "" at the top. Equipment is not part of the key.
func promoted(key: String) -> String:
	var u := unit(key)
	if u.is_empty() or u["rank"] + 1 >= ranks.size():
		return ""
	var v := u.duplicate()
	v["rank"] += 1
	return _key_of(v)


## The same soldier on a horse, or off it.
func with_horse(key: String, mounted: bool) -> String:
	var v := unit(key).duplicate()
	v["mounted"] = mounted
	return _key_of(v)


## The same soldier with a shield, or without.
func with_shield(key: String, shield: bool) -> String:
	var v := unit(key).duplicate()
	v["shield"] = shield
	return _key_of(v)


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
	var noun: String = (t["female_plural"] if plural else t["female_name"]) if u["female"] else (t["plural"] if plural else t["name"])
	return "%s %s %s%s%s" % [rules["ranks"][u["rank"]]["name"], rules["cultures"][u["culture"]]["adjective"],
		"mounted " if u["mounted"] else "", noun, " with shields" if u["shield"] and plural else (" with shield" if u["shield"] else "")]


func hp(key: String) -> int:
	var u := unit(key)
	if u.is_empty():
		return 60
	return int(rules["base"]["hp"]) + int(rules["ranks"][u["rank"]]["hp"])


## Combat strength of one soldier with the given weapon and armour ("" for none), a rough
## number for autoresolve and for AI parties judging each other: (attack + defence) × hit
## points, scaled by rank and horse. A shielded soldier is counted with his shield.
func strength(key: String, weapon := "", armour := "") -> float:
	var u := unit(key)
	if u.is_empty():
		return 1.0
	var t: Dictionary = rules["types"][u["type"]]
	var atk := float(rules["base"]["atk"]) + float(t["atk"]) + item_power(weapon)
	var def := float(rules["base"]["def"]) + float(t["def"]) + item_power(armour)
	if u["shield"]:
		def += item_power(shield()) * 0.6
	var s := maxf(1.0, atk + def) * hp(key) / 100.0 * float(rules["ranks"][u["rank"]]["power"])
	if u["mounted"]:
		s *= float(rules["mounted"]["power"])
	# quality tells more than numbers: power grows faster than the man's sum of parts
	var q: Dictionary = rules["quality"]
	return pow(s, float(q["exponent"])) / pow(float(q["reference"]), float(q["exponent"]) - 1.0)


## Silver per day, by rank; mounted men cost more.
func wage(key: String) -> float:
	var u := unit(key)
	if u.is_empty():
		return 1.0
	var w := float(rules["base"]["wage"]) * float(rules["ranks"][u["rank"]]["wage"])
	if u["mounted"]:
		w *= float(rules["mounted"]["wage"])
	return snappedf(w, 0.1)


## A man raised from a template: about his wage (on foot).
func wage_of_template(template: String) -> float:
	var t: Dictionary = rules["templates"][template]
	return float(rules["base"]["wage"]) * float(rules["ranks"][ranks.find(t["rank"])]["wage"])


## How fast this soldier lets a group travel the map, relative to a walker.
func speed_factor(key: String) -> float:
	var u := unit(key)
	if u.is_empty():
		return 1.0
	return float(rules["mounted"]["speed"]) if u["mounted"] else 1.0


# --- raising groups ------------------------------------------------------------------

## Raises `n` soldiers of a people from a template (troops.json "templates") into a group:
## the men, each with one weapon of his type, one armour, a shield if shielded and a horse if
## mounted, all in the default gear (troops.json "default_gear") unless the template has its
## own ("gear": weapon_material, armour_material, quality). `female_share` of them are women.
func raise_into(g: Group, rng: RandomNumberGenerator, culture: String, template: String, n: int, female_share := 0.0) -> void:
	if not rules["cultures"].has(culture):
		culture = "torc"
	var c: Dictionary = rules["cultures"][culture]
	var t: Dictionary = rules["templates"][template]
	var gear: Dictionary = t.get("gear", {})
	var m := int(gear.get("weapon_material", rules["default_gear"]["material"]))
	var am := int(gear.get("armour_material", m))
	var q := int(gear.get("quality", rules["default_gear"]["quality"]))
	var mix: Dictionary = t["mix"]
	var total := 0.0
	for k in mix:
		total += float(mix[k])
	# how many men of each line of the mix: drawn one by one for a few, by shares for many
	var picks := {}
	if n < 100:
		for i in n:
			var x := rng.randf() * total
			var pick: String = mix.keys()[0]
			for k in mix:
				x -= float(mix[k])
				if x <= 0.0:
					pick = k
					break
			picks[pick] = int(picks.get(pick, 0)) + 1
	else:
		for k in mix:
			picks[k] = _chance_round(n * float(mix[k]) / total, rng)
	for pick in picks:
		var cnt: int = picks[pick]
		var p: PackedStringArray = pick.split("/") # type/shield/armour/mount
		var riders := 0
		if bool(c["can_mount"]):
			riders = cnt if p[3] == "mounted" else _chance_round(cnt * float(c.get("mounted_share", 0.0)), rng)
		var armour := p[2] if p[2] == "light" or bool(c["can_heavy"]) else "light"
		var wk: String = rules["types"][p[0]]["weapon"]
		for mounted in [false, true]:
			var men := riders if mounted else cnt - riders
			if men <= 0:
				continue
			var kit := {item_key(wk, weapon_form(wk), m, q): 1, item_key(armour, "armour", am, q): 1}
			if p[1] == "shield":
				kit[shield()] = 1
			if mounted:
				kit[horse(q)] = 1
			var women := men if female_share >= 1.0 else (_chance_round(men * female_share, rng) if female_share > 0.0 else 0)
			if men - women > 0:
				g.add_men(self, make_key(culture, p[0], mounted, p[1] == "shield", t["rank"]), men - women, kit)
			if women > 0:
				g.add_men(self, make_key(culture, p[0], mounted, p[1] == "shield", t["rank"], true), women, kit)


## x rounded down or up, up with the chance of its fraction.
static func _chance_round(x: float, rng: RandomNumberGenerator) -> int:
	return int(x) + (1 if rng.randf() < x - floorf(x) else 0)


func random_name(rng: RandomNumberGenerator, culture: String, female: bool) -> String:
	var lists: Dictionary = names.get(culture, names.get("torc"))
	var pool: Array = lists["f" if female else "m"]
	return pool[rng.randi_range(0, pool.size() - 1)]

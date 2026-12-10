class_name Hero
extends RefCounted
## A named character: lords, caravan masters, companions, the player.
##
## Unlike generic troops, each one has a character sheet (data/characters/rules.json):
## four attributes, skills capped by a third of their attribute, weapon proficiencies capped
## by weapon mastery, and levels earned with experience, each bringing points to spend.

var id := 0
var name := ""
var female := false
var culture := ""
var age := 30
var clan := "" # realm or family, "" if landless
var traits: Array[String] = [] # see Traits
var equipment := {} # slot -> item id
var alive := true
# family and lands (Lords)
var noble := false # a lord or one of his family: their lives move on (Lords.year)
var holdings: Array[int] = [] # settlement ids held
var father := 0 # character ids, 0 for none
var mother := 0
var spouse := 0
var children: Array[int] = []
var owned: Array[int] = [] # under an owning gender law: the people this character owns
var owner := 0 # and who owns this one
var bred := false # an owned person: bred by the owner, or not
var partner := false # owned as a partner (not as a daughter, sister... owned by kin)
var slave := false # a person of no house, owned
var group_id := 0 # the group this character is in (every living character is in one: WorldSim.place)
var rivals: Array[int] = [] # lords this one is at war with over an inheritance
var gender_opinion := "egalitarian" # see Gender
var religion := "" # to be decided

# character sheet
var level := 1
var xp := 0
var attributes := {} # attribute -> value
var skills := {} # skill -> 0..10
var proficiencies := {} # proficiency -> value
var attribute_points := 0
var skill_points := 0
var proficiency_points := 0
var renown := 0
var prestige := {} # culture -> what your name is worth to them, earned (see Reputation)
var trustworthiness := {} # culture -> how far that people knows you keep your word
var relations := {} # character id -> how they stand with you
var hp := 0 # current hit points; max_hp() when unhurt


func _init() -> void:
	var r := CharacterRules.get_shared()
	var st: Dictionary = r.data["start"]
	for a in r.attributes:
		attributes[a] = int(st["attribute"])
	for s in r.skills:
		skills[s] = 0
	for p in r.proficiencies:
		proficiencies[p] = int(st["proficiency"])
	attribute_points = int(st["attribute_points"])
	skill_points = int(st["skill_points"])
	proficiency_points = int(st["proficiency_points"])
	hp = max_hp()


# --- reading the sheet -------------------------------------------------------------------

func attribute(a: String) -> int:
	return int(attributes.get(a, 0))


func skill(s: String) -> int:
	return int(skills.get(s, 0))


func proficiency(p: String) -> int:
	return int(proficiencies.get(p, 0))


func skill_cap(s: String) -> int:
	var r := CharacterRules.get_shared()
	return r.skill_cap(attribute(r.skill_attribute(s)))


func proficiency_cap() -> int:
	return CharacterRules.get_shared().proficiency_cap(skill("weapon_mastery"))


func max_hp() -> int:
	var h: Dictionary = CharacterRules.get_shared().data["hit_points"]
	return int(h["base"]) + int(h["per_strength"]) * attribute("strength") + int(h["per_toughness"]) * skill("toughness")


## How many men this hero can lead in one party (troops and other heroes).
func party_limit() -> int:
	var p: Dictionary = CharacterRules.get_shared().data["party_size"]
	return int(p["base"]) + int(p["per_charisma"]) * attribute("charisma") \
		+ int(p["per_leadership"]) * skill("leadership") + int(p["per_renown_100"]) * (renown / 100)


func xp_to_next() -> int:
	return CharacterRules.get_shared().xp_for_level(level + 1) - xp


# --- spending points ---------------------------------------------------------------------

func can_raise_attribute(_a: String) -> bool:
	return attribute_points > 0


func raise_attribute(a: String) -> bool:
	if not can_raise_attribute(a):
		return false
	attribute_points -= 1
	attributes[a] = attribute(a) + 1
	match a:
		"intelligence":
			skill_points += 1
		"agility":
			proficiency_points += 5
		"strength":
			hp += 1
	return true


func can_raise_skill(s: String) -> bool:
	return skill_points > 0 and skill(s) < skill_cap(s)


func raise_skill(s: String) -> bool:
	if not can_raise_skill(s):
		return false
	skill_points -= 1
	skills[s] = skill(s) + 1
	if s == "toughness":
		hp += 2
	return true


func can_raise_proficiency(p: String) -> bool:
	return proficiency_points > 0 and proficiency(p) < proficiency_cap()


## One point buys more while a proficiency is low, less as it grows.
func raise_proficiency(p: String) -> bool:
	if not can_raise_proficiency(p):
		return false
	proficiency_points -= 1
	var gain := maxi(1, 4 - proficiency(p) / 60)
	proficiencies[p] = mini(proficiency_cap(), proficiency(p) + gain)
	return true


## Weapons get better with use, up to the cap.
func practice(p: String, amount: int) -> void:
	proficiencies[p] = mini(proficiency_cap(), proficiency(p) + amount)


# --- experience --------------------------------------------------------------------------

## Adds experience; returns how many levels were gained.
func add_xp(amount: int) -> int:
	var r := CharacterRules.get_shared()
	xp += amount
	var gained := 0
	while level < r.max_level() and xp >= r.xp_for_level(level + 1):
		level += 1
		gained += 1
		var per: Dictionary = r.data["per_level"]
		attribute_points += int(per["attribute_points"])
		skill_points += int(per["skill_points"])
		proficiency_points += int(per["proficiency_points"])
	return gained


# --- generated characters ----------------------------------------------------------------

## A generated character of a role ("trader", "warrior", "lord", "scout", "healer"), with
## a level from the role's range and every point spent along the role's build.
static func generate(rng: RandomNumberGenerator, units: UnitDB, p_id: int, p_culture: String, role: String) -> Hero:
	var r := CharacterRules.get_shared()
	var h := Hero.new()
	h.id = p_id
	h.culture = p_culture
	h.female = rng.randf() < (0.15 if role == "warrior" else 0.2)
	h.name = units.random_name(rng, p_culture, h.female)
	h.age = rng.randi_range(22, 55)
	h.traits = Traits.roll(rng)
	var rr: Dictionary = r.data["roles"].get(role, r.data["roles"]["warrior"])
	var lv: Array = rr["level"]
	var target := rng.randi_range(int(lv[0]), int(lv[1]))
	var build: Dictionary = r.data["builds"][rr["build"]]
	# grow up level by level, spending as a player would
	h.spend_points(rng, build)
	while h.level < target:
		h.add_xp(r.xp_for_level(h.level + 1) - h.xp)
		h.spend_points(rng, build)
	h.renown = rng.randi_range(0, 30) * h.level
	h.hp = h.max_hp()
	# Gear: a melee weapon and armour in the default gear, and a horse.
	var m := int(units.rules["default_gear"]["material"])
	var q := int(units.rules["default_gear"]["quality"])
	h.equipment["weapon"] = UnitDB.item_key("melee", units.weapon_form("melee"), m, q)
	h.equipment["armour"] = UnitDB.item_key("heavy" if role in ["lord", "warrior"] else "light", "armour", m, q)
	if role != "healer":
		h.equipment["mount"] = UnitDB.horse(q)
	return h


## Spends every unspent point by the build's weights. A skill at its cap takes an
## attribute point for its attribute when one is left, as a player would; attribute points
## still unspent go by the build's attribute weights.
func spend_points(rng: RandomNumberGenerator, build: Dictionary) -> void:
	var r := CharacterRules.get_shared()
	var absolute := int(r.data["skill_max"])
	while skill_points > 0:
		var s := _weighted(rng, build["skills"], func(k: String) -> bool:
			return skill(k) < absolute and (can_raise_skill(k) or attribute_points > 0))
		if s == "":
			break
		if not can_raise_skill(s):
			raise_attribute(r.skill_attribute(s))
			if not can_raise_skill(s):
				continue
		raise_skill(s)
	while attribute_points > 0:
		var a := _weighted(rng, build["attributes"], func(_k: String) -> bool: return true)
		if a == "":
			break
		raise_attribute(a)
		# intelligence brings a skill point: spend it too
		while skill_points > 0:
			var s2 := _weighted(rng, build["skills"], func(k: String) -> bool: return can_raise_skill(k))
			if s2 == "":
				break
			raise_skill(s2)
	while proficiency_points > 0:
		var p := _weighted(rng, build["proficiencies"], func(k: String) -> bool: return can_raise_proficiency(k))
		if p == "":
			break
		raise_proficiency(p)


func _weighted(rng: RandomNumberGenerator, weights: Dictionary, allowed: Callable) -> String:
	var total := 0.0
	for k in weights:
		if allowed.call(k):
			total += float(weights[k])
	if total <= 0.0:
		return ""
	var x := rng.randf() * total
	for k in weights:
		if not allowed.call(k):
			continue
		x -= float(weights[k])
		if x <= 0.0:
			return k
	return ""


# --- saving ------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"id": id, "name": name, "female": female, "culture": culture, "age": age,
		"clan": clan, "equipment": equipment, "alive": alive, "level": level, "xp": xp, "attributes": attributes,
		"skills": skills, "proficiencies": proficiencies, "attribute_points": attribute_points,
		"skill_points": skill_points, "proficiency_points": proficiency_points,
		"renown": renown, "hp": hp, "prestige": prestige, "trustworthiness": trustworthiness, "relations": relations,
		"noble": noble, "holdings": holdings, "father": father, "mother": mother, "spouse": spouse, "children": children,
		"owned": owned, "owner": owner, "bred": bred, "gender_opinion": gender_opinion, "religion": religion, "slave": slave, "rivals": rivals, "traits": traits, "partner": partner, "group_id": group_id}


static func from_dict(d: Dictionary) -> Hero:
	var h := Hero.new()
	for k in ["id", "age", "level", "xp", "attribute_points", "skill_points", "proficiency_points", "renown", "hp"]:
		if d.has(k):
			h.set(k, int(d[k]))
	for k in ["name", "culture", "clan"]:
		if d.has(k):
			h.set(k, str(d[k]))
	h.female = bool(d.get("female", false))
	h.alive = bool(d.get("alive", true))
	for k in ["attributes", "skills", "proficiencies", "equipment"]:
		var src: Dictionary = d.get(k, {})
		var dst: Dictionary = h.get(k)
		for kk in src:
			dst[kk] = int(src[kk]) if k != "equipment" else src[kk]
	for k in ["prestige", "trustworthiness"]:
		# saves from before the rename kept trustworthiness as "honor"
		var src: Dictionary = d.get(k, d.get("honor", {}) if k == "trustworthiness" else {})
		for c in src:
			h.get(k)[c] = int(src[c])
	h.noble = bool(d.get("noble", false))
	for k in ["father", "mother", "spouse", "owner"]:
		h.set(k, int(d.get(k, 0)))
	for x in d.get("owned", []):
		h.owned.append(int(x))
	h.bred = bool(d.get("bred", false))
	h.slave = bool(d.get("slave", false))
	for t in d.get("traits", []):
		h.traits.append(t)
	h.partner = bool(d.get("partner", false))
	h.group_id = int(d.get("group_id", 0))
	for x in d.get("rivals", []):
		h.rivals.append(int(x))
	h.gender_opinion = d.get("gender_opinion", "egalitarian")
	h.religion = d.get("religion", "")
	for x in d.get("holdings", []):
		h.holdings.append(int(x))
	for x in d.get("children", []):
		h.children.append(int(x))
	var rel: Dictionary = d.get("relations", {})
	for id in rel:
		h.relations[int(id)] = int(rel[id])
	return h

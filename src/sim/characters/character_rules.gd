class_name CharacterRules
extends RefCounted
## The character rules of data/characters/rules.json: attributes, skills, proficiencies,
## experience and how generated characters spend their points. Loaded once, shared.

const PATH := "res://data/characters/rules.json"

static var _shared: CharacterRules

var data := {}
var attributes: Array[String] = []
var skills: Array[String] = []
var proficiencies: Array[String] = []


static func get_shared() -> CharacterRules:
	if _shared == null:
		_shared = CharacterRules.new()
		_shared.data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		for k in _shared.data["attributes"]:
			_shared.attributes.append(k)
		for k in _shared.data["skills"]:
			_shared.skills.append(k)
		for k in _shared.data["proficiencies"]:
			_shared.proficiencies.append(k)
	return _shared


func skill_attribute(s: String) -> String:
	return data["skills"][s]["attribute"]


func skill_scope(s: String) -> String:
	return data["skills"][s]["scope"]


func skill_name(s: String) -> String:
	return data["skills"][s]["name"]


func attribute_name(a: String) -> String:
	return data["attributes"][a]["name"]


func proficiency_name(p: String) -> String:
	return data["proficiencies"][p]["name"]


func max_level() -> int:
	return int(data["xp"]["max_level"])


## Total experience needed to reach `level`, counted from level 1.
func xp_for_level(level: int) -> int:
	if level <= 1:
		return 0
	return int(float(data["xp"]["base"]) * pow(level - 1, float(data["xp"]["exponent"])))


func skill_cap(attribute_value: int) -> int:
	return mini(int(data["skill_max"]), attribute_value / int(data["skill_per_attribute"]))


func proficiency_cap(weapon_mastery: int) -> int:
	var c: Dictionary = data["proficiency_cap"]
	return mini(int(c["max"]), int(c["base"]) + int(c["per_weapon_mastery"]) * weapon_mastery)


## A d20 roll for a band (battles and events): d20 + the best hero's skill + attribute/4
## (+ proficiency/40 if the spec names one) against spec["dc"]; 20 always succeeds, 1 always
## fails. Returns {die, mod, total, dc, ok, skill (its name)}.
static func roll(heroes: Array[Hero], spec: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var best := 0.0
	for h in heroes:
		var m := float(h.skill(spec["skill"])) + float(h.attribute(spec.get("attr", "intelligence"))) / 4.0
		if spec.has("proficiency"):
			m += float(h.proficiency(spec["proficiency"])) / 40.0
		best = maxf(best, m)
	var d := rng.randi_range(1, 20)
	var mod := int(floor(best))
	return {"die": d, "mod": mod, "total": d + mod, "dc": int(spec["dc"]),
		"ok": d == 20 or (d != 1 and d + mod >= int(spec["dc"])),
		"skill": get_shared().skill_name(spec["skill"])}


## "Tracking roll, 11 or more", for a choice's button.
static func roll_hint(spec: Dictionary) -> String:
	return "%s roll, %d or more" % [get_shared().skill_name(spec["skill"]), int(spec["dc"])]

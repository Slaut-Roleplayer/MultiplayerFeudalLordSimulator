class_name Hero
extends RefCounted
## A named character: lords, caravan masters, companions, the player.
## Unlike generic troops, each one has its own skills, traits and equipment.

const SKILLS := ["leadership", "tactics", "trade", "riding", "melee", "archery", "scouting", "medicine", "steward"]
const TRAITS := ["honest", "greedy", "cautious", "daring", "cruel", "generous", "calculating", "proud"]

var id := 0
var name := ""
var female := false
var culture := ""
var age := 30
var faction := "" # people
var clan := "" # realm or family, "" if landless
var skills := {} # skill -> 0..300
var traits: Array[String] = []
var equipment := {} # slot -> item id
var gold := 0.0
var alive := true


## A generated character with skills leaning towards `role` ("trader", "warrior", "lord").
static func generate(rng: RandomNumberGenerator, units: UnitDB, p_id: int, p_culture: String, role: String) -> Hero:
	var h := Hero.new()
	h.id = p_id
	h.culture = p_culture
	h.faction = p_culture
	h.female = rng.randf() < (0.15 if role == "warrior" else 0.2)
	h.name = units.random_name(rng, p_culture, h.female)
	h.age = rng.randi_range(22, 55)
	for s in SKILLS:
		h.skills[s] = rng.randi_range(5, 60)
	match role:
		"trader":
			h.skills["trade"] = rng.randi_range(60, 180)
			h.skills["steward"] = rng.randi_range(30, 120)
			h.skills["scouting"] = rng.randi_range(20, 90)
		"warrior":
			h.skills["melee"] = rng.randi_range(60, 160)
			h.skills["riding"] = rng.randi_range(30, 140)
			h.skills["tactics"] = rng.randi_range(20, 100)
		"lord":
			h.skills["leadership"] = rng.randi_range(60, 200)
			h.skills["tactics"] = rng.randi_range(40, 160)
			h.skills["melee"] = rng.randi_range(40, 140)
	var pool := TRAITS.duplicate()
	for i in rng.randi_range(1, 2):
		var t: String = pool.pop_at(rng.randi_range(0, pool.size() - 1))
		h.traits.append(t)
	# Gear: borrow the kit of a mid-tier soldier of their people.
	var kit_unit := ""
	for uid in units.by_culture.get(p_culture, []):
		if int(units.units[uid]["tier"]) == 2:
			kit_unit = uid
			break
	if kit_unit == "":
		kit_unit = "caravan_guard"
	for item_id in units.units[kit_unit]["gear"]:
		h.equipment[units.item(item_id).get("slot", "weapon")] = item_id
	return h


func skill(s: String) -> int:
	return int(skills.get(s, 0))


func to_dict() -> Dictionary:
	return {"id": id, "name": name, "female": female, "culture": culture, "age": age,
		"faction": faction, "clan": clan, "skills": skills, "traits": traits,
		"equipment": equipment, "gold": gold, "alive": alive}

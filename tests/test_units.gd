extends SceneTree
## Checks the unit, item and name data, and character generation.
##   godot --headless --script res://tests/test_units.gd

var failures := 0


func _init() -> void:
	var u := UnitDB.load_default()
	print("%d units, %d items, %d peoples with names" % [u.units.size(), u.items.size(), u.names.size()])
	for id in u.units:
		var un: Dictionary = u.units[id]
		for gear in un["gear"]:
			check(u.items.has(gear), "%s: unknown gear %s" % [id, gear])
		for up in un["upgrades"]:
			check(u.units.has(up), "%s: unknown upgrade %s" % [id, up])
			check(int(u.units[up]["tier"]) > int(un["tier"]), "%s upgrades sideways to %s" % [id, up])
		check(u.strength(id) > 0.0, "%s has no strength" % id)
	var slots := ["weapon", "shield", "ranged", "armour", "helmet", "mount"]
	for id in u.items:
		check(u.items[id]["slot"] in slots, "%s: odd slot" % id)
	var econ := EconomyDB.load_default()
	for culture in econ.cultures:
		check(u.names.has(culture), "no names for " + culture)
		check(u.recruit_of(culture) != "caravan_guard", "no tier 1 recruit for " + culture)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for culture in econ.cultures:
		var h := Hero.generate(rng, u, 1, culture, "trader")
		check(h.name != "" and h.skill("trade") >= 60, "bad trader for " + culture)
		check(not h.equipment.is_empty(), "%s trader has no gear" % culture)
	var h := Hero.generate(rng, u, 2, "ulus", "lord")
	print("sample lord: %s, %d, %s, leadership %d, gear %s" % [h.name, h.age, h.traits, h.skill("leadership"), h.equipment.values()])
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: " + what)

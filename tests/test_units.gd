extends SceneTree
## Checks soldiers (composed unit keys), item and name data, and character generation.
##   godot --headless --script res://tests/test_units.gd

var failures := 0


func _init() -> void:
	var u := UnitDB.load_default()
	var econ := EconomyDB.load_default()
	print("%d peoples with troops, %d items, %d experience levels" % [u.cultures().size(), u.items.size(), u.levels.size()])
	for id in u.items:
		check(u.items[id]["slot"] in ["shield", "mount"], "%s: odd slot" % id)

	# equipment: power sums, price multiplies
	var spear := u.item_info(UnitDB.item_key("polearm", "spear", 2, 1))
	check(spear["name"] == "standard bronze spear", "named: " + str(spear["name"]))
	check(spear["power"] == 7 + 1 and spear["price"] == 36.0, "bronze 7 + standard 1, price 36 × 1")
	var steel := u.item_info(UnitDB.item_key("melee", "sword", 4, 3))
	check(steel["name"] == "exceptional steel sword" and steel["power"] == 15 and steel["price"] == 1080.0, "exceptional steel sword")
	check(u.item_name(UnitDB.item_key("melee", "sword", 0, 0)) == "crude stone club", "no stone swords: " + u.item_name(UnitDB.item_key("melee", "sword", 0, 0)))
	check(u.item_name(UnitDB.item_key("heavy", "armour", 3, 2)) == "good iron mail", "armour name")
	for kind in ["melee", "polearm", "ranged", "light", "heavy"]:
		var last_p := -1.0
		var last_c := -1.0
		for m in UnitDB.MATERIALS:
			var it := u.item_info(UnitDB.item_key(kind, "armour" if kind in ["light", "heavy"] else u.equipment["kinds"][kind]["forms"].keys()[0], m, 1))
			check(it["power"] > last_p and it["price"] > last_c, "%s: material %d not better and dearer" % [kind, m])
			last_p = it["power"]
			last_c = it["price"]
	for m in UnitDB.MATERIALS:
		var l := u.item_info(UnitDB.item_key("light", "armour", m, 1))
		var h := u.item_info(UnitDB.item_key("heavy", "armour", m, 1))
		check(h["power"] > l["power"], "heavy protects more than light")

	# the user's example
	var k := UnitDB.make_key("irami", "polearm", 2, 1, true, true, 3, 1, true, "novice")
	check(u.name(k) == "novice Irami mounted heavy spearman", "named: " + u.name(k))
	var gear_names := PackedStringArray()
	for it in u.gear(k):
		gear_names.append(u.item_name(it))
	print("example: %s — strength %.1f, wage %.1f, worth %d: %s" % [u.name(k), u.strength(k), u.wage(k), u.gear_value(k), ", ".join(gear_names)])

	# every people's raised soldiers are valid, with real gear
	var combos := 0
	for c in u.cultures():
		check(econ.cultures.has(c), "troops for an unknown people " + c)
		check(u.names.has(c), "no names for " + c)
		for t in u.rules["templates"]:
			if t.begins_with("_"):
				continue
			var rng0 := RandomNumberGenerator.new()
			rng0.seed = 3
			for key in u.raise(rng0, c, t, 40):
				combos += 1
				check(u.is_unit(key), "not a unit: " + key)
				check(u.strength(key) > 0.0 and u.wage(key) > 0.0, "no stats: " + key)
				for it in u.gear(key):
					check(not u.item_info(it).is_empty(), "%s: unknown gear %s" % [key, it])
	print("%d kinds of soldier raised" % combos)
	for c in econ.cultures:
		check(u.cultures().has(c), "no troops for " + c)

	# better soldiers cost and weigh more
	var novice := UnitDB.make_key("torc", "polearm", 3, 1, true, false, 2, 1, false, "novice")
	var elite := UnitDB.make_key("torc", "polearm", 3, 1, true, false, 2, 1, false, "elite")
	var heavy := u.regeared(novice, {"heavy": true})
	var rider := u.regeared(novice, {"mounted": true})
	var better := u.regeared(novice, {"wm": 4, "wq": 3})
	check(u.strength(elite) > u.strength(novice) and u.wage(elite) > u.wage(novice), "experience matters")
	check(u.strength(heavy) > u.strength(novice) and u.speed_factor(heavy) < 1.0, "heavy armour: stronger, slower")
	check(u.strength(rider) > u.strength(novice) and u.speed_factor(rider) > 1.0, "horses: stronger, faster")
	check(u.strength(better) > u.strength(novice) and u.wage(better) == u.wage(novice), "better weapons: stronger, same wage")
	check(u.regear_cost(novice, better) == u.item_info(u.weapon_item(better))["price"], "regearing pays for the new weapon")
	check(u.regear_cost(heavy, novice) == u.item_info(u.armour_item(novice))["price"], "going light buys light armour")
	check(u.promoted(novice) == UnitDB.make_key("torc", "polearm", 3, 1, true, false, 2, 1, false, "trained"), "promotion keeps gear")
	check(u.promoted(elite) == "", "no promotion past elite")
	check(u.name(UnitDB.make_key("thalassoi", "polearm", 2, 1, true, true, 2, 1, false, "veteran"), true) == "veteran Thalassian heavy hoplites", "plural")

	# raising and training a group
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var g := Group.new()
	g.add_all(u.raise(rng, "ulus", "warband", 200))
	check(g.troop_count() == 200, "raised 200")
	var mounted := 0
	for key in g.troops:
		if u.unit(key)["mounted"]:
			mounted += int(g.troops[key])
	check(mounted > 120, "the Ulus ride (%d of 200)" % mounted)
	var p := Group.new()
	p.add_all(u.raise(rng, "torc", "peasants", 30))
	var promoted := 0
	for d in 200:
		promoted += p.train(1.0, u)
	check(p.troop_count() == 30, "training keeps everyone")
	check(promoted >= 30, "200 days of drill promote everyone at least once (%d)" % promoted)
	print("after 200 days: " + p.describe_troops(u))

	# characters
	for c in econ.cultures:
		var h := Hero.generate(rng, u, 1, c, "trader")
		check(h.name != "" and h.skill("trade") >= 1, "bad trader for " + c)
		check(not h.equipment.is_empty(), "%s trader has no gear" % c)
	var lord := Hero.generate(rng, u, 2, "ulus", "lord")
	print("sample lord: %s, %d, %s, leadership %d, gear %s" % [lord.name, lord.age, lord.traits, lord.skill("leadership"), lord.equipment.values()])
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

extends SceneTree
## Checks soldiers (composed unit keys), item and name data, and character generation.
##   godot --headless --script res://tests/test_units.gd

var failures := 0


func _init() -> void:
	var u := UnitDB.load_default()
	var econ := EconomyDB.load_default()
	print("%d peoples with troops, %d items, %d experience levels" % [u.cultures().size(), u.items.size(), u.levels.size()])
	var slots := ["weapon", "shield", "ranged", "armour", "helmet", "mount"]
	for id in u.items:
		check(u.items[id]["slot"] in slots, "%s: odd slot" % id)

	# the user's example
	var k := UnitDB.make_key("irami", "polearm", true, true, true, "novice")
	check(u.name(k) == "novice Irami mounted heavy spearman", "named: " + u.name(k))
	print("example: %s — strength %.1f, wage %.1f, gear %s" % [u.name(k), u.strength(k), u.wage(k), u.gear(k)])

	# every combination of every people is a valid soldier with sane numbers and real gear
	var combos := 0
	for c in u.cultures():
		check(econ.cultures.has(c), "troops for an unknown people " + c)
		check(u.names.has(c), "no names for " + c)
		for w in UnitDB.WEAPONS:
			for shield in [false, true]:
				for heavy in [false, true]:
					for mounted in [false, true]:
						for lv in u.levels:
							var key := UnitDB.make_key(c, w, shield, heavy, mounted, lv)
							combos += 1
							check(u.is_unit(key), "not a unit: " + key)
							check(u.strength(key) > 0.0 and u.wage(key) > 0.0, "no stats: " + key)
							for it in u.gear(key):
								check(u.items.has(it), "%s: unknown gear %s" % [key, it])
	print("%d soldier kinds" % combos)
	for c in econ.cultures:
		check(u.cultures().has(c), "no troops for " + c)

	# better soldiers cost and weigh more
	var novice := UnitDB.make_key("torc", "polearm", true, false, false, "novice")
	var elite := UnitDB.make_key("torc", "polearm", true, false, false, "elite")
	var heavy := UnitDB.make_key("torc", "polearm", true, true, false, "novice")
	var rider := UnitDB.make_key("torc", "polearm", true, false, true, "novice")
	check(u.strength(elite) > u.strength(novice) and u.wage(elite) > u.wage(novice), "experience matters")
	check(u.strength(heavy) > u.strength(novice) and u.speed_factor(heavy) < 1.0, "heavy armour: stronger, slower")
	check(u.strength(rider) > u.strength(novice) and u.speed_factor(rider) > 1.0, "horses: stronger, faster")
	check(u.promoted(novice) == UnitDB.make_key("torc", "polearm", true, false, false, "trained"), "promotion")
	check(u.promoted(elite) == "", "no promotion past elite")
	check(u.name(UnitDB.make_key("thalassoi", "polearm", true, true, false, "veteran"), true) == "veteran Thalassian heavy hoplites", "plural")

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

extends SceneTree
## Checks soldiers (composed unit keys), item and name data, and character generation.
##   godot --headless --script res://tests/test_units.gd

var failures := 0


func _init() -> void:
	var u := UnitDB.load_default()
	var econ := EconomyDB.load_default()
	print("%d peoples, %d ranks" % [u.rules["cultures"].size(), u.ranks.size()])
	check(u.items.has(u.horse()), "the horse is an item")

	# equipment: power sums, price multiplies
	var spear := u.item_info(UnitDB.item_key("polearm", "spear", 2, 1))
	check(spear["name"] == "standard bronze spear", "named: " + str(spear["name"]))
	check(spear["power"] == 7 + 1 and spear["price"] == 36.0, "bronze 7 + standard 1, price 36 × 1")
	var steel := u.item_info(UnitDB.item_key("melee", "sword", 4, 3))
	check(steel["name"] == "exceptional steel sword" and steel["power"] == 15 and steel["price"] == 1080.0, "exceptional steel sword")
	check(u.item_name(UnitDB.item_key("heavy", "armour", 3, 2)) == "good iron mail", "armour name")
	for kind in ["melee", "polearm", "ranged", "light", "heavy"]:
		var last_p := -1.0
		var last_c := -1.0
		for m in UnitDB.MATERIALS:
			var it := u.item_info(UnitDB.item_key(kind, "armour" if kind in ["light", "heavy"] else u.weapon_form(kind), m, 1))
			check(it["power"] > last_p and it["price"] > last_c, "%s: material %d not better and dearer" % [kind, m])
			last_p = it["power"]
			last_c = it["price"]
	for m in UnitDB.MATERIALS:
		var l := u.item_info(UnitDB.item_key("light", "armour", m, 1))
		var h := u.item_info(UnitDB.item_key("heavy", "armour", m, 1))
		check(h["power"] > l["power"], "heavy protects more than light")

	# units: three types, mounted variants, ranks
	check(u.name("spearman/novice") == "novice spearman", "named: " + u.name("spearman/novice"))
	check(u.name("mounted_archer/veteran", true) == "veteran mounted archers", "named: " + u.name("mounted_archer/veteran", true))
	check(u.promoted("fighter/novice") == "fighter/trained" and u.promoted("fighter/elite") == "", "ranks")
	check(u.is_unit("mounted_fighter/elite") and not u.is_unit("knight/novice"), "only our types")
	check(u.strength("spearman/novice", UnitDB.item_key("polearm", "spear", 4, 3)) > u.strength("spearman/novice", UnitDB.item_key("polearm", "spear", 1, 1)), "better weapons, stronger")
	check(u.strength("spearman/elite") > u.strength("spearman/novice"), "rank matters")
	check(u.strength("mounted_spearman/novice") > u.strength("spearman/novice") and u.speed_factor("mounted_spearman/novice") > 1.0, "horses: stronger, faster")

	# raising: men and their equipment go into the group
	for c in u.cultures():
		check(econ.cultures.has(c), "troops for an unknown people " + c)
		check(u.names.has(c), "no names for " + c)
		for t in u.rules["templates"]:
			if t.begins_with("_"):
				continue
			var rng0 := RandomNumberGenerator.new()
			rng0.seed = 3
			var g0 := Group.new()
			u.raise_into(g0, rng0, c, t, 40)
			check(g0.troop_count() == 40, "%s %s: raised 40" % [c, t])
			for key in g0.troops:
				check(u.is_unit(key), "not a unit: " + key)
			for id in g0.items:
				check(not u.item_info(id).is_empty(), "unknown item " + id)
			var eq0 := g0.equipment(u)
			check(eq0["spare"].is_empty(), "%s %s: everyone raised is equipped, nothing spare" % [c, t])
	for c in econ.cultures:
		check(u.cultures().has(c), "no troops for " + c)

	# equipment: each type takes the best of its kind, higher ranks first; the rest is spare
	var g := Group.new()
	g.add_troops("spearman/veteran", 2)
	g.add_troops("spearman/novice", 3)
	g.add_troops("archer/novice", 2)
	var best_spear := UnitDB.item_key("polearm", "spear", 4, 2)
	var plain_spear := UnitDB.item_key("polearm", "spear", 1, 1)
	var sword := UnitDB.item_key("melee", "sword", 3, 1)
	var bow := UnitDB.item_key("ranged", "bow", 2, 1)
	var mail := UnitDB.item_key("heavy", "armour", 3, 1)
	var linen := UnitDB.item_key("light", "armour", 1, 1)
	g.add_item(best_spear, 2)
	g.add_item(plain_spear, 6)
	g.add_item(sword, 3)
	g.add_item(bow, 1)
	g.add_item(mail, 2)
	g.add_item(linen, 10)
	var eq := g.equipment(u)
	check(eq["use"]["spearman/veteran"]["weapons"].get(best_spear, 0) == 2, "veterans get the best spears")
	check(eq["use"]["spearman/novice"]["weapons"].get(plain_spear, 0) == 3, "novices the plain ones")
	check(eq["use"]["archer/novice"]["weapons"].get(bow, 0) == 1, "one bow for two archers")
	check(not eq["use"]["archer/novice"]["weapons"].has(sword), "archers don't take swords")
	check(eq["spare"].get(plain_spear, 0) == 3 and eq["spare"].get(sword, 0) == 3, "the rest is spare")
	check(eq["use"]["spearman/veteran"]["armour"].get(mail, 0) == 2, "best armour to the highest rank")
	check(eq["spare"].get(linen, 0) == 5, "spare armour")
	var before := g.strength(u)
	g.add_item(UnitDB.item_key("polearm", "spear", 4, 3), 3)
	check(g.strength(u) > before, "better weapons in the inventory are taken up")

	# ranks don't change equipment
	var gg := Group.new()
	gg.add_troops("fighter/novice", 10)
	gg.add_item(sword, 10)
	var items_before := gg.items.duplicate()
	var promoted := 0
	for d in 300:
		promoted += gg.train(1.0, u)
	check(promoted >= 10 and gg.troop_count() == 10, "training promotes")
	check(gg.items == items_before, "promotion leaves the equipment alone")
	print("after 300 days: " + gg.describe_troops(u))

	# horses: given from the inventory, they make the mounted variant
	gg.add_item(u.horse(), 4)
	var top := "fighter/seasoned"
	var had := int(gg.troops.get(top, 0))
	check(had >= 2 and gg.give_horses(u, top, 10) == mini(4, had), "only as many horses as are spare")
	var mk := u.with_horse(top, true)
	check(gg.troops.has(mk), "mounted variant")
	check(gg.give_horses(u, mk, -2) == 2 and int(gg.equipment(u)["spare"].get(u.horse(), 0)) == 2, "dismounting returns horses")

	# characters
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for c in econ.cultures:
		var h := Hero.generate(rng, u, 1, c, "trader")
		check(h.name != "" and h.skill("trade") >= 1, "bad trader for " + c)
		check(h.equipment.has("weapon") and h.equipment.has("armour"), "%s trader has no gear" % c)
	var lord := Hero.generate(rng, u, 2, "ulus", "lord")
	print("sample lord: %s, %d, %s, leadership %d, gear %s" % [lord.name, lord.age, lord.traits, lord.skill("leadership"), lord.equipment.values()])
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

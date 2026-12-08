extends SceneTree
## Checks soldiers (composed unit keys), item and name data, and character generation.
##   godot --headless --script res://tests/test_units.gd

var failures := 0


func _init() -> void:
	var u := UnitDB.load_default()
	var econ := EconomyDB.load_default()
	print("%d peoples, %d ranks" % [u.rules["cultures"].size(), u.ranks.size()])
	check(u.item_name(UnitDB.horse(0)) == "nag" and u.item_name(UnitDB.horse(3)) == "warhorse", "horses come in qualities")
	check(u.item_info(UnitDB.horse(3))["price"] > u.item_info(UnitDB.horse(1))["price"], "a warhorse costs more")
	check(UnitDB.worse_horse(UnitDB.horse(2)) == UnitDB.horse(1) and UnitDB.worse_horse(UnitDB.horse(0)) == UnitDB.horse(0), "horses lose ranks down to a nag")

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

	# units: people, three types (and mounted), shield or not, rank
	var sp := UnitDB.make_key("irami", "spearman", true, true, "novice")
	check(sp == "irami/mounted_spearman/shield/novice", "key: " + sp)
	check(u.name(sp) == "novice Irami mounted spearman with shield", "named: " + u.name(sp))
	check(u.name("torc/archer/noshield/veteran", true) == "veteran Torc archers", "named: " + u.name("torc/archer/noshield/veteran", true))
	check(u.promoted("torc/fighter/noshield/novice") == "torc/fighter/noshield/trained" and u.promoted("torc/fighter/noshield/elite") == "", "ranks")
	check(u.is_unit("ulus/mounted_fighter/shield/elite") and not u.is_unit("torc/knight/noshield/novice"), "only our types")
	var plain_sp := "torc/spearman/noshield/novice"
	check(u.strength(plain_sp, UnitDB.item_key("polearm", "spear", 4, 3)) > u.strength(plain_sp, UnitDB.item_key("polearm", "spear", 1, 1)), "better weapons, stronger")
	check(u.strength("torc/spearman/shield/novice") > u.strength(plain_sp), "shields help")
	check(u.strength("torc/spearman/noshield/elite") > u.strength(plain_sp), "rank matters")
	check(u.strength("torc/mounted_spearman/noshield/novice") > u.strength(plain_sp), "horses help")

	# raising: men come with their kit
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
			check(g0.items.is_empty(), "%s %s: nothing spare when raised" % [c, t])
			for key in g0.troops:
				check(u.is_unit(key), "not a unit: " + key)
				var use := g0.stack_use(u, key)
				for slot in ["weapon", "armour"]:
					var got := 0
					for id in use[slot]:
						got += int(use[slot][id])
					check(got == int(g0.troops[key]), "%s: everyone has a %s" % [key, slot])
	for c in econ.cultures:
		check(u.cultures().has(c), "no troops for " + c)

	# giving to a specific stack: it keeps the best, one per man; the rest goes back
	var g := Group.new()
	var vet := "torc/spearman/shield/veteran"
	var nov := "torc/spearman/shield/novice"
	var arch := "torc/archer/noshield/novice"
	var plain_spear := UnitDB.item_key("polearm", "spear", 1, 1)
	var best_spear := UnitDB.item_key("polearm", "spear", 4, 2)
	var sword := UnitDB.item_key("melee", "sword", 3, 1)
	g.add_men(u, vet, 2, {plain_spear: 1})
	g.add_men(u, nov, 3, {plain_spear: 1})
	g.add_men(u, arch, 2)
	g.add_item(best_spear, 2)
	g.add_item(sword, 3)
	check(g.give(u, arch, sword, 3) == 0, "archers can't be given swords")
	check(g.give(u, nov, best_spear, 2) == 2, "give two good spears to the novices")
	check(g.stack_use(u, nov)["weapon"].get(best_spear, 0) == 2, "the novices use them")
	check(g.stack_use(u, vet)["weapon"].get(best_spear, 0) == 0, "not the veterans: it went to whom it was given")
	check(g.items.get(plain_spear, 0) == 2, "the two plain spears they replaced went back")
	var plain_mail := UnitDB.item_key("heavy", "armour", 1, 1)
	g.add_item(plain_mail, 10)
	check(g.give(u, vet, plain_mail, 10) == 10 and g.items.get(plain_mail, 0) == 8, "extras come straight back")

	# rank doesn't change equipment: promoted men keep theirs
	var gg := Group.new()
	gg.add_men(u, "torc/fighter/noshield/novice", 10, {sword: 1})
	var promoted := 0
	for d in 300:
		promoted += gg.train(1.0, u)
	check(promoted >= 10 and gg.troop_count() == 10, "training promotes")
	var swords := 0
	for k in gg.troops:
		swords += int(gg.stack_use(u, k)["weapon"].get(sword, 0))
	check(swords == 10 and gg.items.is_empty(), "everyone still has his sword")
	print("after 300 days: " + gg.describe_troops(u))

	# horses and shields: given from the inventory, they make the variant
	var top := "torc/fighter/noshield/seasoned"
	var had := int(gg.troops.get(top, 0))
	gg.add_item(u.horse(), 4)
	check(had >= 2 and gg.give_horses(u, top, 10) == mini(4, had), "only as many horses as are spare")
	var mk := u.with_horse(top, true)
	check(gg.stack_use(u, mk)["weapon"].get(sword, 0) == int(gg.troops[mk]), "the riders kept their swords")
	check(gg.give_horses(u, mk, -2) == 2 and int(gg.items.get(u.horse(), 0)) == 2, "dismounting returns horses")
	gg.add_item(u.shield(), 1)
	check(gg.give_shields(u, top, 3) == 1 and gg.troops.has(u.with_shield(top, true)), "one shield, one shielded man")

	# equip all: everything pooled, best to the highest ranks
	g.equip_all(u)
	check(g.stack_use(u, vet)["weapon"].get(best_spear, 0) == 2, "equip all: the veterans get the best spears")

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

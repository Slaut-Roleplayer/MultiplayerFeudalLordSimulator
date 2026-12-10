extends SceneTree
## Reputation: prestige and trustworthiness per culture, relations per character; clothes and slaves
## count toward prestige; events change them.
##   godot --headless --script res://tests/test_reputation.gd

var failures := 0


func _init() -> void:
	var w := WorldData.load_default()
	var sim := WorldSim.new()
	sim.setup(w)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var g := Group.new()
	g.cargo = sim.db.zeros()
	g.basis = sim.db.zeros()
	g.gold = 1000.0
	sim.units.raise_into(g, rng, "torc", "warband", 10)
	var h := Hero.new()
	h.id = 1
	g.heroes.append(h)

	check(Reputation.prestige(h, "torc")["total"] == Gender.prestige(h, "torc"), "a nobody starts with nothing but his gender")
	g.add_item(UnitDB.clothes(3), 1)
	check(Reputation.wear(h, g, UnitDB.clothes(3)) and not g.items.has(UnitDB.clothes(3)), "wear rich robes from the band's items")
	var p1 := int(Reputation.prestige(h, "torc")["total"])
	for i in 5:
		g.slaves.append(Slaves.make(true, 20, "torc"))
	check(int(Reputation.prestige(h, "torc")["clothes"]) == 15 and int(Reputation.prestige(h, "torc")["total"]) == p1, "clothes count; the band's slaves don't")
	Reputation.add_prestige(h, "torc", 10)
	check(Reputation.prestige(h, "torc")["total"] == p1 + 10 and Reputation.prestige(h, "ulus")["name"] == 0, "a name is made with one people, not all")
	Reputation.add_trustworthiness(h, "irami", -500)
	check(Reputation.trustworthiness(h, "irami") == -100 and Reputation.trustworthiness(h, "torc") == 0, "trustworthiness per people, within its range")
	var boss: Hero = sim.caravans()[0].heroes[0]
	Reputation.add_relation(h, boss.id, 12)
	check(Reputation.relation(h, boss.id) == 12 and sim.character(boss.id) == boss, "relations by character id")
	var back := Hero.from_dict(h.to_dict())
	check(back.prestige.get("torc", 0) == 10 and back.trustworthiness.get("irami", 0) == -100 and back.relations.get(boss.id, 0) == 12 and back.equipment["clothes"] == UnitDB.clothes(3), "saved and loaded")

	# clothes are priced and sold by clothiers
	check(sim.units.item_info(UnitDB.clothes(3))["price"] > sim.units.item_info(UnitDB.clothes(0))["price"], "finer clothes cost more")
	var clothiers := 0
	for sid in sim.slot_of:
		var m := sim.merchants_of(sid)
		if "clothier" in m.kinds:
			clothiers += 1
			for it in m.stock["clothier"]:
				check(UnitDB.is_clothes(it), "a clothier sells clothes")
	print("%d settlements with a clothier" % clothiers)
	check(clothiers > 0, "some settlements have a clothier")

	# events change trustworthiness and prestige with the local people
	var ev := CampaignEvents.new()
	ev.setup(sim, g, h, rng)
	ev.context = {"role": "village", "culture": "ulus", "settlement": ""}
	ev.choose(ev.cards["feud"], 1)
	check(Reputation.trustworthiness(h, "ulus") < 0, "taking the rich family's silver as judge costs trustworthiness with the locals")
	check(not ev.holds({"trustworthiness_at_least": 0}) and ev.holds({"trustworthiness_below": 0}), "trustworthiness conditions")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

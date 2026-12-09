extends SceneTree
## A band's daily life: eating, morale, and what low morale leads to; captives sold anywhere.
##   godot --headless --script res://tests/test_upkeep.gd

var failures := 0


func _init() -> void:
	var w := WorldData.load_default()
	var sim := WorldSim.new()
	sim.setup(w)
	var db := sim.db
	var u := sim.units
	var rng := RandomNumberGenerator.new()
	rng.seed = 4

	# fed on grain alone vs a varied, finer table
	var plain := _band(sim, rng, 30, {"grain": 100.0})
	var fine := _band(sim, rng, 30, {"grain": 30.0, "fish": 20.0, "livestock": 20.0, "beer": 15.0, "wine": 15.0})
	for d in 20:
		Upkeep.day(plain, db, u, rng)
		Upkeep.day(fine, db, u, rng)
	print("after 20 days: grain only %d (%s), varied %d (%s)" % [plain.morale, plain.morale_why, fine.morale, fine.morale_why])
	check(fine.morale > plain.morale + 10, "varied, finer food keeps spirits higher")
	var ate := 100.0 - plain.cargo[db.index["grain"]]
	check(ate >= 20 * 31 * 0.1 - 0.5, "everyone eats a ration a day (%.1f eaten, some may have gone missing)" % ate)

	# hunger: no food, morale falls, then men desert
	var hungry := _band(sim, rng, 40, {})
	for d in 25:
		Upkeep.day(hungry, db, u, rng)
	print("hungry band after 25 days: morale %d, %d men left" % [hungry.morale, hungry.troop_count()])
	check(hungry.morale < 25, "hunger crushes morale")
	check(hungry.troop_count() < 40, "men desert")
	check(Upkeep.speed_factor(hungry) < 1.0, "a miserable band marches slowly")
	check(Upkeep.battle_factor(hungry) < Upkeep.battle_factor(fine), "low morale weakens a band in battle")
	var guards := _band(sim, rng, 10, {})
	guards.prisoners = {"irami/spearman/shield/novice": 12}
	check(Upkeep.mouths(_band(sim, rng, 5, {})) == 6 and Upkeep.mouths(guards) == guards.troop_count() + 1 + 12, "mouths: men, heroes, prisoners")

	# captives sell in towns too, and AI winners take and sell them
	var town := sim.merchants_of(67)
	check(town.buys_slaves(), "towns buy slaves too")
	var c: Group = sim.caravans()[0]
	c.prisoners = {"torc/fighter/noshield/novice": 3}
	var gold := c.gold
	var sold := sim.sell_captives(c, sim.slot_of[67])
	check(sold == 3 and c.gold > gold, "an AI group sells its captives where it arrives")

	# pay: more pay, higher spirits; no pay, low spirits; wages follow the rate
	var paid := _band(sim, rng, 20, {"grain": 100.0})
	var stingy := _band(sim, rng, 20, {"grain": 100.0})
	paid.pay_rate = 2.0
	stingy.pay_rate = 0.0
	for d in 20:
		Upkeep.day(paid, db, u, rng)
		Upkeep.day(stingy, db, u, rng)
	print("double pay %d, no pay %d" % [paid.morale, stingy.morale])
	check(paid.morale > stingy.morale + 20, "pay moves morale")
	check(paid.wages(u) > 0.0 and stingy.wages(u) == 0.0, "wages follow the pay rate")

	# guarding prisoners costs no morale; slave women raise it, eat, and take captive room
	var with_pris := _band(sim, rng, 20, {"grain": 200.0})
	var without := _band(sim, rng, 20, {"grain": 200.0})
	with_pris.prisoners = {"torc/fighter/noshield/novice": 6}
	for d in 20:
		Upkeep.day(with_pris, db, u, rng)
		Upkeep.day(without, db, u, rng)
	check(absf(with_pris.morale - without.morale) < 0.5, "guarding prisoners costs no morale")
	var keep := _band(sim, rng, 20, {"grain": 200.0})
	var room := keep.captive_room()
	for i in 4:
		keep.slaves.append(Slaves.make(true, 20, "torc"))
	check(keep.captive_room() == room - 4, "slaves take captive room")
	check(Upkeep.mouths(keep) == keep.troop_count() + 1 + 4, "slaves eat")
	var plain2 := _band(sim, rng, 20, {"grain": 200.0})
	for d in 20:
		Upkeep.day(keep, db, u, rng)
		Upkeep.day(plain2, db, u, rng)
	check(keep.morale > plain2.morale + 3, "slave women raise morale (%d vs %d)" % [keep.morale, plain2.morale])

	# by age and gender: young women most, old women less but still, men little for men
	var men_band := _band(sim, rng, 20, {})
	men_band.slaves = [Slaves.make(true, 20, "torc")]
	var young := Slaves.morale(men_band, u)
	men_band.slaves = [Slaves.make(true, 60, "torc")]
	var granny := Slaves.morale(men_band, u)
	men_band.slaves = [Slaves.make(false, 20, "torc")]
	var lad := Slaves.morale(men_band, u)
	print("one slave for 20 men: young woman %.2f, woman of 60 %.2f, young man %.2f" % [young, granny, lad])
	check(young > granny and granny > 0.0 and lad > 0.0 and lad < granny, "young women most, older women still, men a little (for men)")
	var amazons := Group.new()
	sim.units.raise_into(amazons, rng, "torc", "warband", 20, 1.0)
	amazons.slaves = [Slaves.make(false, 20, "torc")]
	var for_women := Slaves.morale(amazons, u)
	check(absf(for_women - young) < 0.01, "men slaves lift women troops as women slaves lift men (%.2f)" % for_women)
	var names := amazons.describe_troops(u)
	print("amazon band: " + names)
	check("women" in names or "spearwomen" in names, "women troops are named so")

	# slave women are bought and sold in towns
	var m := town
	m.market.stock[sim.db.index["slave_women"]] = 3.0
	var buyer := _band(sim, rng, 10, {})
	var g0 := buyer.gold
	check(m.buy_slave(buyer, rng) and buyer.slaves.size() == 1 and buyer.gold < g0, "buy a slave woman in a town")
	var s0: Dictionary = buyer.slaves[0]
	check(s0["female"] and int(s0["age"]) >= 16 and s0["culture"] == m.market.culture, "a young woman of the market's people (%s)" % str(s0))
	var old := Slaves.make(true, 60, "torc")
	check(m.price_of_slave(old) < m.price_of_slave(s0) * 0.5, "an old woman sells for far less")
	check(m.sell_slave(buyer, 0) and buyer.slaves.is_empty(), "and sell her again")
	# a big army: a good commander, many kinds of food, better pay, a string of victories
	var plain3 := _band(sim, rng, 10, {"grain": 50.0})
	var grand := _band(sim, rng, 10, {"grain": 50.0, "fish": 50.0, "livestock": 50.0, "wine": 50.0, "beer": 50.0, "salt": 50.0})
	grand.leader().skills["leadership"] = 8
	grand.pay_rate = 2.0
	for i in 10:
		Upkeep.after_battle(grand, true)
	print("army size: plain %d, grand %d" % [plain3.size_limit(db), grand.size_limit(db)])
	check(grand.size_limit(db) > plain3.size_limit(db) * 4, "commander, food, pay and victories make a large army")
	Upkeep.after_battle(grand, false)
	check(grand.victories == 0, "a defeat ends the string")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func _band(sim: WorldSim, rng: RandomNumberGenerator, n: int, food: Dictionary) -> Group:
	var g := Group.new()
	g.cargo = sim.db.zeros()
	g.basis = sim.db.zeros()
	g.gold = 1000.0
	g.morale = 60.0
	sim.units.raise_into(g, rng, "torc", "warband", n)
	var h := Hero.new()
	h.attributes["charisma"] = 8
	h.skills["leadership"] = 2
	g.heroes.append(h)
	for id in food:
		g.cargo[sim.db.index[id]] = float(food[id])
	return g


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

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

	# hunger: no food, morale falls, men sicken, then desert
	var hungry := _band(sim, rng, 40, {})
	var news_all: Array[String] = []
	for d in 25:
		news_all.append_array(Upkeep.day(hungry, db, u, rng))
	print("hungry band after 25 days: morale %d, %d men left (%d wounded)" % [hungry.morale, hungry.troop_count(), hungry.wounded_count()])
	check(hungry.morale < 25, "hunger crushes morale")
	check(hungry.troop_count() < 40, "men desert")
	check(hungry.wounded_count() > 0, "men fall sick")
	check(Upkeep.speed_factor(hungry) < 1.0, "a miserable band marches slowly")
	var bad := 0
	for l in news_all:
		if "brawl" in l or "strongbox" in l or "goes missing" in l or "drink" in l or "grumble" in l:
			bad += 1
	print("bad nights: %d; e.g. %s" % [bad, news_all.slice(0, 4)])
	check(bad > 0, "bad things happen in an unhappy camp")
	check(Upkeep.battle_factor(hungry) < Upkeep.battle_factor(fine), "low morale weakens a band in battle")

	# prisoners eat, and rise when the guards are few and glum
	var guards := _band(sim, rng, 10, {})
	guards.prisoners = {"irami/spearman/shield/novice": 12}
	guards.morale = 20.0
	var risen := false
	for d in 30:
		for l in Upkeep.day(guards, db, u, rng):
			if "rise" in l:
				risen = true
	check(risen and guards.prisoners.is_empty(), "prisoners rise and escape")
	check(Upkeep.mouths(_band(sim, rng, 5, {})) == 6 and Upkeep.mouths(guards) == guards.troop_count() + 1, "mouths: men, heroes, prisoners")

	# captives sell in towns too, and AI winners take and sell them
	var town := sim.merchants_of(67)
	check(town.buys_slaves(), "towns buy slaves too")
	var c: Group = sim.caravans()[0]
	c.prisoners = {"torc/fighter/noshield/novice": 3}
	var gold := c.gold
	var sold := sim.sell_captives(c, sim.slot_of[67])
	check(sold == 3 and c.gold > gold, "an AI group sells its captives where it arrives")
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

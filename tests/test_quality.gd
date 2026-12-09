extends SceneTree
## Quality tells: well-armed veterans on horseback rout a crowd of levies.
##   godot --headless --script res://tests/test_quality.gd

var failures := 0


func _init() -> void:
	var w := WorldData.load_default()
	var units := UnitDB.load_default()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var wins := 0
	var lost_share := 0.0
	var levy_lost := 0.0
	for i in 10:
		var knights := _knights(units, 100)
		var levy := Group.new()
		levy.name = "Levy"
		units.raise_into(levy, rng, "torc", "levy", 1000)
		levy.morale = 25.0
		knights.pos = Vector2(1000, 1000)
		levy.pos = knights.pos
		var rep := Battle.close(knights, levy, units, w, rng)
		if rep["winner"] == 0:
			wins += 1
		lost_share += float(rep["lost"][0]) / 100.0
		levy_lost += float(rep["lost"][1])
	print("100 elite steel riders vs 1000 levies: %d/10 won, riders lost %.0f%% on average, levies lost %.0f" % [wins, lost_share * 10.0, levy_lost / 10.0])
	var a := _knights(units, 1)
	var b := Group.new()
	units.raise_into(b, rng, "torc", "levy", 1)
	print("one rider %.1f, one levy man %.1f" % [a.strength(units), b.strength(units)])
	check(wins == 10, "the riders win every time")
	check(lost_share / 10.0 < 0.1, "losing under a tenth of their men")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func _knights(units: UnitDB, n: int) -> Group:
	var g := Group.new()
	g.name = "Riders"
	g.morale = 70.0
	var k := UnitDB.make_key("torc", "fighter", true, true, "elite")
	g.add_men(units, k, n, {UnitDB.item_key("melee", "sword", 4, 3): 1, UnitDB.item_key("heavy", "armour", 4, 3): 1, units.shield(): 1, UnitDB.horse(3): 1})
	return g


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

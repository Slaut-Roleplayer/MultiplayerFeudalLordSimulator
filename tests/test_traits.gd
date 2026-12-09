extends SceneTree
## Traits: 3-4 on average (none to many), never two of a group or a pair; fertility, health
## and beauty follow them; events check them; relationships weigh them.
##   godot --headless --script res://tests/test_traits.gd

var failures := 0


func _init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var total := 0
	var none := 0
	var most := 0
	for i in 2000:
		var t := Traits.roll(rng)
		total += t.size()
		none += 1 if t.is_empty() else 0
		most = maxi(most, t.size())
		for a in t:
			var rest: Array[String] = t.filter(func(x: String) -> bool: return x != a)
			if not Traits.can_take(rest, a):
				failures += 1
				print("FAIL: %s clashes in %s" % [a, t])
	print("traits per character: %.2f on average, %d with none, up to %d" % [total / 2000.0, none, most])
	check(total / 2000.0 > 3.0 and total / 2000.0 < 4.0, "3-4 on average")
	check(none > 0 and most >= 7, "some have none, some many")

	var a := Hero.new()
	a.traits = ["robust", "fertile", "beautiful", "brave", "honest"]
	var b := Hero.new()
	b.traits = ["sickly", "barren", "ugly", "craven", "honest"]
	check(Traits.health(a) < 1.0 and Traits.health(b) > 1.0, "health")
	check(Traits.fertility(a) > 1.0 and Traits.fertility(b) == 0.0, "fertility")
	check(Traits.beauty(a) > 0 and Traits.beauty(b) < 0, "beauty")
	print("opinion between them: %d" % Traits.opinion(a, b))
	check(Traits.opinion(a, b) < 0, "one shared trait, one opposite pair: a poor match")
	var c := Hero.new()
	c.traits = ["brave", "honest"]
	check(Traits.opinion(a, c) > 0, "kindred spirits")

	# events check the player's traits
	var w := WorldData.load_default()
	var sim := WorldSim.new()
	sim.setup(w)
	var ev := CampaignEvents.new()
	var g := Group.new()
	g.heroes.append(a)
	ev.setup(sim, g, a, rng)
	check(ev.holds({"trait": "brave"}) and not ev.holds({"trait": "craven"}) and ev.holds({"not_trait": ["cruel", "craven"]}), "events check traits")

	# the world's characters have them, and lives follow them
	var n := 0
	var t2 := 0
	for id in sim.characters:
		n += 1
		t2 += (sim.characters[id] as Hero).traits.size()
	print("%d characters, %.2f traits each" % [n, float(t2) / n])
	check(float(t2) / n > 2.5, "characters are born with traits")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

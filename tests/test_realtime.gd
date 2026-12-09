extends SceneTree
## Real-time battles (RTSim), run without a screen: the hero fights on his own (hero_ai).
##   godot --headless --script res://tests/test_realtime.gd

var failures := 0


func _init() -> void:
	var w := WorldData.load_default()
	var units := UnitDB.load_default()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4

	# an even fight between two warbands: it ends, and the numbers add up
	var a := _band(units, rng, "warband", 60, "Ours")
	var b := _band(units, rng, "warband", 60, "Theirs")
	var a0 := a.fit_count()
	var b0 := b.fit_count()
	var me := Hero.new()
	me.equipment["weapon"] = UnitDB.item_key("melee", "sword", 2, 1)
	var sim := _run(a, b, units, w, rng, me)
	var rep := sim.report
	print("even fight: winner %d after %.0f s; lost %s, wounded %s; %s" % [rep["winner"], sim.time, rep["lost"], rep["wounded"], rep["log"][-1]])
	check(sim.state == "done", "the battle ends")
	check(a.troop_count() + int(rep["lost"][0]) - int(rep["wounded"][0]) == a0 and b.troop_count() + int(rep["lost"][1]) - int(rep["wounded"][1]) == b0, "every fallen man is counted: dead taken from the group, wounded kept")

	# quality: 40 elite riders in steel against 400 levies
	var riders := Group.new()
	riders.name = "Riders"
	riders.morale = 70.0
	var k := UnitDB.make_key("torc", "fighter", true, true, "elite")
	riders.add_men(units, k, 40, {UnitDB.item_key("melee", "sword", 4, 3): 1, UnitDB.item_key("heavy", "armour", 4, 3): 1, units.shield(): 1, UnitDB.horse(3): 1})
	var levy := _band(units, rng, "levy", 400, "Levy")
	levy.morale = 25.0
	var s2 := _run(riders, levy, units, w, rng, null)
	print("40 elite riders vs 400 levies: winner %d after %.0f s, riders lost %d, levies lost %d" % [s2.report["winner"], s2.time, s2.report["lost"][0], s2.report["lost"][1]])
	check(s2.report["winner"] == 0, "the riders win")
	check(int(s2.report["lost"][0]) <= 12, "losing few")

	# waves: a big battle never puts more than the cap on the field
	var big_a := _band(units, rng, "warband", 400, "Big")
	var big_b := _band(units, rng, "levy", 900, "Bigger")
	var s3 := RTSim.new()
	big_a.pos = Vector2(1000, 1000)
	big_b.pos = big_a.pos
	s3.setup(big_a, big_b, units, w, rng, null)
	s3.hero_ai = true
	var most := 0
	var t0 := Time.get_ticks_msec()
	for i in 60 * 30:
		s3.step(1.0 / 30.0)
		var on := 0
		for m in s3.soldiers:
			if m.active():
				on += 1
		most = maxi(most, on)
		if s3.state == "done":
			break
	print("big battle: %d men at most on the field; %.1f ms a step" % [most, float(Time.get_ticks_msec() - t0) / maxf(1.0, s3.time * 30.0)])
	check(most <= int(RTSim.rules()["max_on_field"]) + 5, "the cap holds")

	# orders and formations
	var s4 := RTSim.new()
	var oa := _band(units, rng, "warband", 30, "A")
	var ob := _band(units, rng, "warband", 30, "B")
	oa.pos = Vector2(1000, 1000)
	ob.pos = oa.pos
	s4.setup(oa, ob, units, w, rng, null)
	s4.order(0, ["infantry"], "move", Vector2(600, 300))
	s4.formation(0, ["infantry"], "square")
	for i in 30 * 16:
		s4.step(1.0 / 30.0)
	var c := s4._centre(0, "infantry", Vector2.ZERO)
	print("after 16 s the infantry's centre is at %s" % c)
	check(c.distance_to(Vector2(600, 300)) < 80.0, "a group moves where it is told")
	var line := s4.shape("line", 10, Vector2.ZERO, Vector2.RIGHT)
	var wedge := s4.shape("wedge", 10, Vector2.ZERO, Vector2.RIGHT)
	check(line.size() == 10 and wedge.size() == 10 and line[0] != wedge[0], "formations place every man")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func _band(units: UnitDB, rng: RandomNumberGenerator, template: String, n: int, name: String) -> Group:
	var g := Group.new()
	g.name = name
	g.morale = 50.0
	units.raise_into(g, rng, "torc", template, n)
	return g


func _run(a: Group, b: Group, units: UnitDB, w: WorldData, rng: RandomNumberGenerator, me: Hero) -> RTSim:
	var s := RTSim.new()
	a.pos = Vector2(1000, 1000)
	b.pos = a.pos
	s.setup(a, b, units, w, rng, me)
	s.hero_ai = true
	for i in 30 * 600:
		s.step(1.0 / 30.0)
		if s.state == "done":
			break
	return s


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

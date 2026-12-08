extends SceneTree
## Plays many of the player's battles (TacticalBattle) with random choices and orders, and
## checks they end, keep their counts straight, and that the stronger side usually wins.
##   godot --headless --script res://tests/test_tactical.gd

var failures := 0
var u: UnitDB
var w: WorldData


func _init() -> void:
	u = UnitDB.load_default()
	w = WorldData.load_default()
	var rules := TacticalBattle.rules()
	for e in rules["events"]:
		for c in e["choices"]:
			if c.has("roll"):
				check(c.has("success") and c.has("failure"), "%s: a roll needs both outcomes" % e["id"])
				check(CharacterRules.get_shared().skills.has(c["roll"]["skill"]), "%s: unknown skill %s" % [e["id"], c["roll"]["skill"]])
	var at := w.hex.centre(w.settlement_hex[w.settlements[0]["id"]])
	var wins := 0
	var events := {}
	var rolls := 0
	var retreats := 0
	var rounds := 0
	for i in 300:
		var rng := RandomNumberGenerator.new()
		rng.seed = 5000 + i
		var me := _band(rng, "torc", "warband", 40, true)
		var foe := _band(rng, "irami", "caravan_guard", 20, false)
		me.pos = at
		foe.pos = at
		var tb := TacticalBattle.new()
		tb.setup(me, foe, u, w, rng)
		tb.start()
		var steps := 0
		while tb.state != "done" and steps < 100:
			steps += 1
			if tb.state == "event":
				events[tb.event["id"]] = int(events.get(tb.event["id"], 0)) + 1
				var cs := tb.choices()
				var ok := []
				for j in cs.size():
					if cs[j]["ok"]:
						ok.append(j)
				tb.choose(ok[rng.randi() % ok.size()])
				if not tb.last_roll.is_empty():
					rolls += 1
			else:
				var os := tb.orders().filter(func(o: Dictionary) -> bool: return o["ok"] and o["id"] != "retreat")
				if i % 50 == 0:
					tb.give_order("retreat")
				else:
					tb.give_order(os[rng.randi() % os.size()]["id"])
		check(tb.state == "done", "battle %d never ends" % i)
		rounds += tb.round
		var rep := tb.report
		check(foe.troop_count() + rep["lost"][1] - rep["wounded"][1] == 20 and foe.wounded_count() == rep["wounded"][1], "counts (%d+%d-%d)" % [foe.troop_count(), rep["lost"][1], rep["wounded"][1]])
		check(me.fit_count() + rep["lost"][0] - rep["wounded"][0] <= 40 and me.wounded_count() >= 0, "our count")
		if rep["winner"] == 0:
			wins += 1
		if rep.get("retreat", false):
			retreats += 1
	print("40 warriors vs 20 caravan guards: %d/300 won, %.1f rounds on average, %d rolls, %d retreats" % [wins, rounds / 300.0, rolls, retreats])
	print("events seen: %s" % events)
	check(wins > 200, "the stronger side wins most battles")
	check(events.size() >= 8, "a good spread of events")
	check(rolls > 100, "dice get rolled")
	check(retreats >= 3, "retreating ends the battle")

	# a sample battle, for reading
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 77
	var a := _band(rng2, "torc", "warband", 25, true)
	var b := _band(rng2, "varangar", "warband", 25, false)
	a.pos = at
	b.pos = at
	b.name = "Varangar raiders"
	var t := TacticalBattle.new()
	t.setup(a, b, u, w, rng2)
	t.start()
	while t.state != "done":
		if t.state == "event":
			t.choose(0 if t.choices()[0]["ok"] else 1)
		else:
			t.give_order("advance" if t.round % 3 else "charge")
	for l in t.log:
		print("  " + l)
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func _band(rng: RandomNumberGenerator, culture: String, template: String, n: int, hero: bool) -> Group:
	var g := Group.new()
	g.name = "band"
	g.gold = 1000.0
	u.raise_into(g, rng, culture, template, n)
	if hero:
		g.heroes.append(Hero.generate(rng, u, 1, culture, "lord"))
	return g


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

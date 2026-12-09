extends SceneTree
## Campaign events: cards load, conditions gate them, choices cost and roll, outcomes chain.
##   godot --headless --script res://tests/test_events.gd

var failures := 0


func _init() -> void:
	var w := WorldData.load_default()
	var sim := WorldSim.new()
	sim.setup(w)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var g := Group.new()
	g.cargo = sim.db.zeros()
	g.basis = sim.db.zeros()
	g.gold = 1000.0
	g.morale = 60.0
	sim.units.raise_into(g, rng, "torc", "warband", 20)
	var h := Hero.new()
	h.attributes["charisma"] = 9
	h.attributes["intelligence"] = 9
	h.skills["leadership"] = 3
	g.heroes.append(h)
	var ev := CampaignEvents.new()
	ev.setup(sim, g, h, rng)
	ev.context = {"role": "", "culture": "torc", "settlement": ""}
	check(ev.cards.size() >= 20, "%d event cards load" % ev.cards.size())

	# every card is well formed: choices, chained ids exist, skills exist
	var skills: Array[String] = CharacterRules.get_shared().skills
	for id in ev.cards:
		var e: Dictionary = ev.cards[id]
		check(e.has("title") and e.has("text") and e["choices"].size() > 0, id + " has a title, text and choices")
		for c in e["choices"]:
			var outs := [c.get("outcome", {})]
			if c.has("roll"):
				check(skills.has(c["roll"]["skill"]), id + ": roll skill exists")
				check(c.has("success") and c.has("failure"), id + ": a roll has both outcomes")
				outs = [c["success"], c["failure"]]
			for o in outs:
				for k in ["next"]:
					if o.has(k):
						check(ev.cards.has(o[k]), id + " leads to " + o[k])
				if o.has("fight"):
					for k in ["on_win", "on_loss"]:
						if o["fight"].has(k):
							check(ev.cards.has(o["fight"][k]), id + " fight leads to " + o["fight"][k])

	# conditions: a settlement event does not come up in the wild; a wild one does
	ev.context["role"] = ""
	var got := {}
	for i in 200:
		ev.last_seen.clear()
		var e := ev.draw("day")
		if not e.is_empty():
			got[e["id"]] = true
	check(got.has("tracks") and not got.has("volunteers"), "the wild draws road events")
	check(not got.has("back_pay"), "no pay grumbling at full pay")
	g.pay_rate = 0.5
	got.clear()
	for i in 200:
		ev.last_seen.clear()
		var e := ev.draw("day")
		if not e.is_empty():
			got[e["id"]] = true
	check(got.has("back_pay"), "pay grumbling at half pay")
	g.pay_rate = 1.0

	# cooldown: once seen, not again soon
	ev.last_seen.clear()
	ev.by_id("tracks")
	var again := false
	for i in 100:
		if ev.draw("day").get("id", "") == "tracks":
			again = true
	check(not again, "an event does not repeat within its cooldown")

	# needs grey a choice out; costs are paid
	var slaver: Dictionary = ev.cards["slaver"]
	g.gold = 50.0
	check(not ev.choices(slaver)[0]["ok"], "can't buy slaves without the silver")
	g.gold = 1000.0
	check(ev.choices(slaver)[0]["ok"], "can with it")
	var res := ev.choose(slaver, 0)
	check(g.slaves.size() == 2 and g.gold == 840.0, "buying two slaves costs 160 and adds two (%s)" % res["summary"])

	# a roll picks an outcome; chained events come back later
	var rolled := 0
	var ok := 0
	for i in 60:
		var r := ev.choose(ev.cards["deserters"], 0)
		rolled += 1
		ok += 1 if r["roll"]["ok"] else 0
	print("deserters: %d/%d recruited" % [ok, rolled])
	check(ok > 0 and ok < rolled, "rolls sometimes win, sometimes lose")

	var r2 := ev.choose(ev.cards["back_pay"], 1)
	check(ev.flags.has("promised_pay") and r2["next"].is_empty() and ev.queued.size() == 1, "a promise sets a flag and queues its sequel")
	check(ev.draw("day", 0.0).is_empty(), "the sequel waits for its day")
	sim.hours += 24 * 7
	check(ev.draw("day", 0.0).get("id", "") == "promise_due", "and comes up when due")
	var m0 := g.morale
	ev.choose(ev.cards["promise_due"], 1)
	check(g.morale < m0 and not ev.flags.has("promised_pay"), "breaking the promise hurts morale and clears the flag")

	# fights: an outcome can start one, and the enemy is raised from it
	var camp: Dictionary = ev.cards["bandit_camp"]
	var f := ev.choose(camp, 1)
	check(not f["fight"].is_empty() and f["fight"]["on_win"] == "bandit_hoard", "attacking starts a fight leading on to the hoard")
	var foe := ev.make_enemy(f["fight"])
	check(foe.troop_count() >= 8 and foe.troop_count() <= 13, "the enemy band is raised (%d men)" % foe.troop_count())

	# a miserable camp has bad nights; a crowd of prisoners plots, and can break out
	g.morale = 20.0
	got.clear()
	for i in 300:
		ev.last_seen.clear()
		var e := ev.draw("day")
		if not e.is_empty():
			got[e["id"]] = true
	check(got.has("brawl") and got.has("grumbling") and got.has("drunk"), "bad nights below 40 morale (%s)" % str(got.keys()))
	g.prisoners = {"torc/fighter/noshield/novice": g.fit_count()}
	got.clear()
	for i in 300:
		ev.last_seen.clear()
		var e := ev.draw("day")
		if not e.is_empty():
			got[e["id"]] = true
	check(got.has("prisoner_plot"), "prisoners plot in a miserable, crowded camp")
	var gold0 := g.gold
	ev.choose(ev.cards["theft"], 0)
	check(g.gold < gold0 and g.gold > gold0 * 0.8, "theft takes a share of the silver")
	g.morale = 60.0

	# effects apply and say what they did
	var before := g.fit_count()
	var s := ev.apply({"recruits": {"template": "peasants", "n": 3}, "morale": -5, "food": {"grain": 4}})
	check(g.fit_count() == before + 3 and g.cargo[sim.db.index["grain"]] >= 4.0, "effects: recruits and food (%s)" % s)
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

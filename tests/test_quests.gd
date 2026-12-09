extends SceneTree
## Quests: the board finds the quest scripts; a merchant's son taken to another town; a
## caravan guarded to its destination; rewards by distance; failure when late or away.
##   godot --headless --script res://tests/test_quests.gd

var failures := 0
var said: Array[String] = []


func _init() -> void:
	var w := WorldData.load_default()
	var sim := WorldSim.new()
	sim.setup(w)
	var band := Group.new()
	band.cargo = sim.db.zeros()
	band.basis = sim.db.zeros()
	var me := Hero.new()
	me.id = 1
	band.heroes.append(me)
	sim.units.raise_into(band, sim.rng, "torc", "warband", 10)
	band.apply_skills(Group.DEFAULT_SPEED, Group.DEFAULT_CAPACITY, sim.units)
	var ctx := QuestContext.new()
	ctx.sim = sim
	ctx.player = me
	ctx.band = band
	ctx.rng = sim.rng
	ctx.log_line = func(l: String) -> void: said.append(l)
	var board := QuestBoard.new()
	board.setup(ctx)
	check(board.kinds.has("escort_son") and board.kinds.has("join_caravan"), "the board finds the quest scripts (%s)" % str(board.kinds.keys()))
	check(QuestLib.reward_for(30) > QuestLib.reward_for(10), "longer journeys pay more")

	# escort a merchant's son
	var town: Market = null
	for m in sim.markets:
		if m.role == "town":
			town = m
			break
	var es: Quest = board.kinds["escort_son"].offer(ctx, town)
	es.kind = "escort_son"
	print(es.text)
	check(es.to_id != town.id and es.reward > 20.0, "a destination and a reward")
	band.pos = town.pos
	board.accept(es)
	check(es.deadline > sim.hours and es.deadline < INF, "a deadline")
	var gold0 := band.gold
	board.arrived(town.id)
	check(es.state == "active", "not done anywhere else")
	board.arrived(es.to_id)
	check(es.state == "done" and band.gold == gold0 + es.reward, "paid on arrival")
	check(Reputation.relation(me, es.giver.id) > 0, "the merchant is grateful")
	check(board.active.is_empty(), "off the list")

	var late: Quest = board.kinds["escort_son"].offer(ctx, town)
	late.kind = "escort_son"
	board.accept(late)
	sim.hours = late.deadline + 1.0
	board.advance()
	check(late.state == "failed" and Reputation.relation(me, late.giver.id) < 0, "too late: failed, and the merchant is angry")

	# guard a caravan
	var jq: Quest = null
	var from: Market = null
	for m in sim.markets:
		var q = board.kinds["join_caravan"].offer(ctx, m)
		if q != null:
			jq = q
			from = m
			break
	check(jq != null, "a caravan master somewhere hires guards")
	if jq != null:
		print(jq.text)
		jq.kind = "join_caravan"
		board.accept(jq)
		var c: Group = jq._caravan(ctx)
		var g0 := band.gold
		for h in 24 * 40:
			sim.advance(1.0)
			band.pos = c.pos
			board.advance()
			if jq.state != "active":
				break
		print("caravan quest: %s (%s)" % [jq.state, said[-1]])
		check(jq.state == "done" and band.gold > g0, "riding with it to the end pays")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

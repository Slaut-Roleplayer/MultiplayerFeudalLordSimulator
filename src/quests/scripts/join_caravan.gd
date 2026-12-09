extends Quest
## A caravan master about to leave hires you as an extra guard: stay with his caravan until it
## reaches where it is going. Paid there, by distance.

const KIND := "join_caravan"


static func offer(ctx: QuestContext, at: Market) -> Quest:
	for c in ctx.sim.caravans():
		if c.naval or c.at != at.slot or c.leader() == null:
			continue
		if c.target < 0 or c.target == at.slot:
			CaravanAI.plan_next(ctx.sim, c, at)
		if c.target < 0 or c.target == at.slot:
			continue
		var to: Market = ctx.sim.markets[c.target]
		var d := QuestLib.hexes(ctx.sim, at.pos, to.pos)
		if d == INF:
			continue
		var q: Quest = load("res://src/quests/scripts/join_caravan.gd").new()
		q.giver = c.leader()
		q.from_id = at.id
		q.to_id = to.id
		q.reward = roundf(QuestLib.reward_for(d) * float(QuestLib.of(KIND)["reward_factor"]))
		q.data = {"caravan": c.id, "hexes": d}
		q.title = "Guard %s's caravan to %s" % [q.giver.name, to.settlement["name"]]
		q.text = "%s's caravan leaves for %s, %d hexes away by road. Ride with it and he pays %d silver when it gets there." % [
			q.giver.name, to.settlement["name"], roundi(d), roundi(q.reward)]
		return q
	return null


func _caravan(ctx: QuestContext) -> Group:
	for c in ctx.sim.groups:
		if c.id == int(data["caravan"]):
			return c
	return null


func on_accept(ctx: QuestContext) -> void:
	deadline = QuestLib.deadline_for(ctx, float(data["hexes"]))
	data["stops"] = _caravan(ctx).visited.size()


func on_hour(ctx: QuestContext) -> void:
	var c := _caravan(ctx)
	if c == null:
		fail(ctx, "%s's caravan is no more." % giver.name)
		return
	var to := ctx.sim.market_of(to_id)
	# a caravan sells and moves on in the hour it arrives: its last stop tells
	if c.visited.size() != int(data["stops"]) and not c.visited.is_empty():
		if c.visited[-1] == to.slot:
			_arrived(ctx, c, to)
		else:
			fail(ctx, "%s's caravan stopped elsewhere." % giver.name)
	elif c.target != to.slot and c.at != ctx.sim.market_of(from_id).slot:
		fail(ctx, "%s's caravan turned off for elsewhere." % giver.name)


func _arrived(ctx: QuestContext, c: Group, to: Market) -> void:
	if QuestLib.near(ctx, to.pos, float(QuestLib.of(KIND)["guard_hexes"])):
		c.gold -= reward # the caravan pays what it promised
		QuestLib.pay(ctx, self, int(QuestLib.of(KIND)["relation"]), 1)
		succeed(ctx, "%s's caravan is in %s: %d silver for your trouble." % [giver.name, QuestLib.place_name(ctx, to_id), roundi(reward)])
	else:
		fail(ctx, "%s's caravan reached %s without you." % [giver.name, QuestLib.place_name(ctx, to_id)])


func status(ctx: QuestContext) -> String:
	var c := _caravan(ctx)
	var with := c != null and QuestLib.near(ctx, c.pos, float(QuestLib.of(KIND)["guard_hexes"]))
	return "%s — %s, %s" % [title, "with the caravan" if with else "away from the caravan", QuestLib.time_left(ctx, deadline)]

extends Quest
## Settlers wait in a town to go and found a village, and want a mercenary company to see
## them there. They set off when you take the job and march only while you are with them
## (within guard_hexes); when they reach their site they found the village (named after
## their leader, the giver), and pay. If they are wiped out on the way, it has failed.

const KIND := "settlers"


static func offer(ctx: QuestContext, at: Market) -> Quest:
	if at.role != "town":
		return null
	var pr := Population.rules()
	if at.people * float(pr["settlers_max_share"]) < float(pr["settlers"][0]):
		return null
	var house := QuestLib.home(ctx, at)
	if house == null:
		return null
	var site := Population.site_for(ctx.sim, at)
	if site == Vector2.INF:
		return null
	var d := QuestLib.hexes(ctx.sim, at.pos, site)
	if d == INF:
		return null
	var r := QuestLib.of(KIND)
	var q: Quest = load("res://src/quests/scripts/settlers.gd").new()
	q.giver = QuestLib.person(ctx, at.culture, ctx.rng.randf() < 0.3, ctx.rng.randi_range(30, 55), house)
	q.from_id = at.id
	q.reward = roundf(QuestLib.reward_for(d) * float(r["reward_factor"]))
	var near := QuestLib.nearest_place(ctx, site)
	q.data = {"site": site, "hexes": d, "near": near.id}
	q.title = "See %s's settlers to their land" % q.giver.name
	q.text = "%s leads families of %s who mean to found a village of their own, %d hexes off by road, past %s. They will not go without armed men around them: %d silver when they are there." % [
		q.giver.name, at.settlement["name"], roundi(d), near.settlement["name"], roundi(q.reward)]
	return q


func on_accept(ctx: QuestContext) -> void:
	var r := QuestLib.of(KIND)
	deadline = QuestLib.deadline_for(ctx, float(data["hexes"])) + 24.0 * float(r["extra_days"])
	var g := Population.send_settlers(ctx.sim, ctx.sim.market_of(from_id), data["site"], giver.name)
	g.gold += reward # what they pay you, carried with them
	ctx.sim.place(giver, g, true)
	data["group"] = g.id
	data["people"] = g.people
	_hold(ctx, g)


## They wait for their escort.
func _hold(ctx: QuestContext, g: Group) -> void:
	if not QuestLib.near(ctx, g.pos, float(QuestLib.of(KIND)["guard_hexes"])):
		g.wait = maxf(g.wait, 1.0)


func _settlers(ctx: QuestContext) -> Group:
	return QuestLib.group(ctx, int(data["group"]))


## The village they founded, if any.
func _village(ctx: QuestContext) -> Market:
	var site: Vector2 = data["site"]
	var step := QuestLib.hex_px(ctx.sim)
	for m in ctx.sim.markets:
		if not m.ruined and m.role == "village" and m.pos.distance_to(site) < step and int(m.settlement.get("population", 0)) > 0 and m.settlement["name"].begins_with(giver.name):
			return m
	return null


func on_hour(ctx: QuestContext) -> void:
	var g := _settlers(ctx)
	if g == null:
		var v := _village(ctx)
		if v != null:
			var r := QuestLib.of(KIND)
			QuestLib.pay(ctx, self, int(r["relation"]), int(r["trustworthiness"]))
			succeed(ctx, "%s is founded. %s pays you %d silver." % [v.settlement["name"], giver.name, roundi(reward)])
		else:
			fail(ctx, "%s's settlers are no more." % giver.name)
		return
	_hold(ctx, g)


## Late or abandoned: they go on without you (and keep their silver).
func on_late(ctx: QuestContext) -> void:
	fail(ctx, "Too late: %s's settlers go on without you." % giver.name)


func status(ctx: QuestContext) -> String:
	var g := _settlers(ctx)
	if g == null:
		return title
	var with := QuestLib.near(ctx, g.pos, float(QuestLib.of(KIND)["guard_hexes"]))
	return "%s — %d people, %d armed; %s, %s" % [title, g.people, g.fit_count(), "marching with you" if with else "waiting for you", QuestLib.time_left(ctx, deadline)]

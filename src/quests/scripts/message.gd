extends Quest
## Someone in a town has a sealed message for a lord whose army is out on the map. Half the
## pay on taking it, the rest from the lord when you reach the army. It moves, and you hear where he
## was last seen only when you reach a settlement (news travels with people). Failing loses
## the sender's trust.

const KIND := "message"


static func offer(ctx: QuestContext, at: Market) -> Quest:
	if at.role == "village":
		return null
	var r := QuestLib.of(KIND)
	var house := QuestLib.home(ctx, at)
	if house == null:
		return null
	var step := QuestLib.hex_px(ctx.sim)
	var pool := []
	for id in ctx.sim.armies:
		var army: Group = ctx.sim.armies[id]
		var lord := army.leader()
		if lord == null or not ctx.sim.groups.has(army) or int(at.settlement.get("lord", 0)) == lord.id:
			continue
		var d := army.pos.distance_to(at.pos) / step
		if d >= float(r["hexes"][0]) and d <= float(r["hexes"][1]):
			pool.append(army)
	if pool.is_empty():
		return null
	var army: Group = pool[ctx.rng.randi() % pool.size()]
	var lord := army.leader()
	var d := army.pos.distance_to(at.pos) / step
	var seen := QuestLib.nearest_place(ctx, army.pos)
	var q: Quest = load("res://src/quests/scripts/message.gd").new()
	q.giver = QuestLib.person(ctx, at.culture, ctx.rng.randf() < 0.4, ctx.rng.randi_range(30, 65), house)
	q.from_id = at.id
	q.reward = roundf(QuestLib.reward_for(d) * float(r["reward_factor"]))
	q.data = {"lord": lord.id, "lord_name": lord.name, "army": army.id, "seen": seen.id, "hexes": d}
	q.title = "A message for %s" % lord.name
	q.text = "%s of %s has a sealed message for %s, whose army was last seen near %s. Half of %d silver now, the rest from %s when it is in %s hands." % [
		q.giver.name, at.settlement["name"], lord.name, seen.settlement["name"], roundi(q.reward), lord.name, QuestLib.his(lord)]
	return q


func on_accept(ctx: QuestContext) -> void:
	var r := QuestLib.of(KIND)
	deadline = QuestLib.deadline_for(ctx, float(data["hexes"])) + 24.0 * float(r["extra_days"])
	ctx.band.gold += floorf(reward * 0.5)
	data["paid"] = floorf(reward * 0.5)


func _army(ctx: QuestContext) -> Group:
	var a: Group = ctx.sim.armies.get(int(data["lord"]))
	return a if a != null and ctx.sim.groups.has(a) else null


func on_hour(ctx: QuestContext) -> void:
	var lord := ctx.sim.character(int(data["lord"]))
	if lord == null or not lord.alive:
		state = "failed" # no blame: there is no one to give it to
		ctx.tell("%s is dead; the message will never reach %s." % [data["lord_name"], QuestLib.him(lord)])
		return
	var a := _army(ctx)
	if a != null and QuestLib.near(ctx, a.pos, float(QuestLib.of(KIND)["reach_hexes"])):
		var rest := reward - float(data["paid"])
		ctx.band.gold += rest
		var r := QuestLib.of(KIND)
		if giver != null:
			Reputation.add_relation(ctx.player, giver.id, int(r["relation"]))
			Reputation.add_trustworthiness(ctx.player, giver.culture, int(r["trustworthiness"]))
		Reputation.add_relation(ctx.player, lord.id, int(r["lord_relation"]))
		succeed(ctx, "%s breaks the seal, reads, and has you paid %d silver." % [data["lord_name"], roundi(rest)])


## News of where he is, in every settlement you reach.
func on_arrive(ctx: QuestContext, _settlement_id: int) -> void:
	var a := _army(ctx)
	if a != null:
		data["seen"] = QuestLib.nearest_place(ctx, a.pos).id


func on_late(ctx: QuestContext) -> void:
	var r := QuestLib.of(KIND)
	QuestLib.blame(ctx, self, int(r["fail_relation"]), int(r["fail_trustworthiness"]))
	fail(ctx, "Too late: the message for %s is worth nothing now, and %s took your silver for nothing." % [data["lord_name"], giver.name])


func on_abandon(ctx: QuestContext) -> void:
	var r := QuestLib.of(KIND)
	QuestLib.blame(ctx, self, int(r["fail_relation"]), int(r["fail_trustworthiness"]))
	fail(ctx, "You gave up the message for %s." % data["lord_name"])


func status(ctx: QuestContext) -> String:
	return "%s — last heard of near %s, %s" % [title, QuestLib.place_name(ctx, int(data["seen"])), QuestLib.time_left(ctx, deadline)]

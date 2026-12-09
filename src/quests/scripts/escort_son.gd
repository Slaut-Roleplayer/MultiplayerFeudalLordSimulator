extends Quest
## A merchant asks you to take his son safely to another town or village. Paid on arrival,
## by distance; the merchant remembers either way.

const KIND := "escort_son"


static func offer(ctx: QuestContext, at: Market) -> Quest:
	var r := QuestLib.of(KIND)
	var to := QuestLib.place_between(ctx, at, float(r["hexes"][0]), float(r["hexes"][1]))
	if to == null:
		return null
	var q: Quest = load("res://src/quests/scripts/escort_son.gd").new()
	var father := QuestLib.person(ctx, at.culture, false, ctx.rng.randi_range(40, 60), "trader")
	var son := QuestLib.person(ctx, at.culture, false, ctx.rng.randi_range(14, 19), "trader")
	son.father = father.id
	father.children.append(son.id)
	var d := QuestLib.hexes(ctx.sim, at.pos, to.pos)
	q.giver = father
	q.to_id = to.id
	q.reward = QuestLib.reward_for(d)
	q.data = {"son": son.id, "hexes": d}
	q.title = "Take %s's son %s to %s" % [father.name, son.name, to.settlement["name"]]
	q.text = "%s, a merchant, wants his son %s brought safely to %s, %d hexes away by road. He pays %d silver on arrival." % [
		father.name, son.name, to.settlement["name"], roundi(d), roundi(q.reward)]
	return q


func on_accept(ctx: QuestContext) -> void:
	deadline = QuestLib.deadline_for(ctx, float(data["hexes"]))
	ctx.tell("%s joins your band." % ctx.sim.character(int(data["son"])).name)


func on_arrive(ctx: QuestContext, settlement_id: int) -> void:
	if settlement_id != to_id:
		return
	var r := QuestLib.of(KIND)
	QuestLib.pay(ctx, self, int(r["relation"]), int(r["honor"]))
	succeed(ctx, "%s is safe in %s: %d silver from his father." % [ctx.sim.character(int(data["son"])).name,
		QuestLib.place_name(ctx, to_id), roundi(reward)])


func on_late(ctx: QuestContext) -> void:
	var r := QuestLib.of(KIND)
	QuestLib.blame(ctx, self, int(r["fail_relation"]), int(r["fail_honor"]))
	fail(ctx, "You did not bring %s to %s in time. His father will not forget it." % [
		ctx.sim.character(int(data["son"])).name, QuestLib.place_name(ctx, to_id)])


func on_abandon(ctx: QuestContext) -> void:
	var r := QuestLib.of(KIND)
	QuestLib.blame(ctx, self, int(r["fail_relation"]), int(r["fail_honor"]))
	fail(ctx, "You left %s to find his own way." % ctx.sim.character(int(data["son"])).name)

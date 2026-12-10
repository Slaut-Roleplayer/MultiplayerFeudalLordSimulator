extends Quest
## The lord of a town or fort wants men for its garrison: N of a kind (fighters, spearmen or
## archers, on foot or mounted), at least of a rank, of any people. Hand them over there
## before the deadline; paid per man by rank (per_man_by_rank), more for riders.

const KIND := "garrison_men"
const PLURAL := {"fighter": "fighters", "spearman": "spearmen", "archer": "archers"}


static func offer(ctx: QuestContext, at: Market) -> Quest:
	if at.role == "village" or not ctx.sim.garrisons.has(at.id):
		return null
	var lord := ctx.sim.character(int(at.settlement.get("lord", 0)))
	if lord == null or not lord.alive:
		return null
	var r := QuestLib.of(KIND)
	var types: Array = PLURAL.keys()
	var type: String = types[ctx.rng.randi() % types.size()]
	var mounted := ctx.rng.randf() < float(r["mounted_chance"])
	var rank := ctx.rng.randi_range(int(r["rank"][0]), int(r["rank"][1]))
	var n := ctx.rng.randi_range(int(r["count"][0]), int(r["count"][1]))
	var each := float(r["per_man_by_rank"][rank]) * (float(r["mounted_factor"]) if mounted else 1.0)
	var q: Quest = load("res://src/quests/scripts/garrison_men.gd").new()
	q.giver = lord
	q.from_id = at.id
	q.to_id = at.id
	q.reward = roundf(each * n)
	var rank_name: String = ctx.sim.units.rules["ranks"][rank]["name"]
	var what := "%s %s%s" % [rank_name, "mounted " if mounted else "", PLURAL[type]]
	q.data = {"type": type, "mounted": mounted, "rank": rank, "n": n, "what": what}
	q.title = "%d men for %s" % [n, at.settlement["name"]]
	q.text = "%s, who holds %s, wants %d %s or better for the garrison, of any people, within %d days: %d silver a man, %d in all." % [
		lord.name, at.settlement["name"], n, what, int(r["days"]), roundi(each), roundi(q.reward)]
	return q


func on_accept(ctx: QuestContext) -> void:
	deadline = ctx.hours() + 24.0 * float(QuestLib.of(KIND)["days"])


func _fits(u: Dictionary) -> bool:
	return u["type"] == data["type"] and bool(u["mounted"]) == bool(data["mounted"]) and int(u["rank"]) >= int(data["rank"])


func actions(ctx: QuestContext) -> Array:
	var here := QuestLib.near(ctx, ctx.sim.market_of(to_id).pos, 1.0)
	var have := QuestLib.count_men(ctx, _fits)
	return [{"label": "Hand over %d men" % int(data["n"]), "ok": here and have >= int(data["n"]), "do": func() -> void: _deliver(ctx)}]


func _deliver(ctx: QuestContext) -> void:
	var g: Group = ctx.sim.garrisons.get(to_id)
	var men := QuestLib.take_men(ctx, int(data["n"]), _fits)
	for k in men:
		if g != null:
			g.add_men(ctx.sim.units, k, int(men[k]))
	var r := QuestLib.of(KIND)
	QuestLib.pay(ctx, self, int(r["relation"]), int(r["trustworthiness"]))
	succeed(ctx, "The men join the garrison of %s. %s pays %d silver." % [QuestLib.place_name(ctx, to_id), giver.name, roundi(reward)])


func status(ctx: QuestContext) -> String:
	return "%s — %s: you have %d of %d, %s" % [title, data["what"], QuestLib.count_men(ctx, _fits), int(data["n"]), QuestLib.time_left(ctx, deadline)]

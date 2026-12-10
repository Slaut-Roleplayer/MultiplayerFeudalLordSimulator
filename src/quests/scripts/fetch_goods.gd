extends Quest
## A merchant wants a load of a good that is dear in his market (its price at least scarce ×
## its base price): bought or taken wherever you like, handed over to him here before the
## deadline. He pays premium × his price at the time he asked.

const KIND := "fetch_goods"


static func offer(ctx: QuestContext, at: Market) -> Quest:
	var r := QuestLib.of(KIND)
	var house := QuestLib.home(ctx, at)
	if house == null:
		return null
	var db := at.db
	var dear := []
	for gi in db.count():
		if String(db.goods[gi]["id"]) in r["not"]:
			continue
		if at.price(gi) >= db.base_price[gi] * float(r["scarce"]):
			dear.append(gi)
	if dear.is_empty():
		return null
	var g: int = dear[ctx.rng.randi() % dear.size()]
	var worth := ctx.rng.randf_range(float(r["worth"][0]), float(r["worth"][1]))
	var qty := maxi(int(r["least"]), roundi(worth / maxf(1.0, at.price(g))))
	var q: Quest = load("res://src/quests/scripts/fetch_goods.gd").new()
	q.giver = QuestLib.person(ctx, at.culture, ctx.rng.randf() < 0.25, ctx.rng.randi_range(28, 60), house)
	q.from_id = at.id
	q.to_id = at.id
	q.reward = roundf(qty * at.price(g) * float(r["premium"]))
	var name := db.good_name(g)
	q.data = {"good": g, "qty": qty, "name": name}
	q.title = "%d %s for %s" % [qty, name, q.giver.name]
	q.text = "%s, a merchant of %s: \"I can't get enough %s here, and I have buyers waiting. Bring me %d %s, however you come by them, within %d days, and I pay %d silver for the lot.\"" % [
		q.giver.name, at.settlement["name"], name, qty, name, int(r["days"]), roundi(q.reward)]
	return q


func on_accept(ctx: QuestContext) -> void:
	deadline = ctx.hours() + 24.0 * float(QuestLib.of(KIND)["days"])


func _have(ctx: QuestContext) -> float:
	var g := int(data["good"])
	return ctx.band.cargo[g] if g < ctx.band.cargo.size() else 0.0


func actions(ctx: QuestContext) -> Array:
	var here := QuestLib.near(ctx, ctx.sim.market_of(to_id).pos, 1.0)
	var ok := here and _have(ctx) >= float(data["qty"])
	return [{"label": "Hand over %d %s" % [int(data["qty"]), data["name"]], "ok": ok, "do": func() -> void: _deliver(ctx)}]


func _deliver(ctx: QuestContext) -> void:
	var g := int(data["good"])
	var qty := float(data["qty"])
	ctx.band.cargo[g] -= qty
	var m := ctx.sim.market_of(to_id)
	m.stock[g] += qty # into his warehouse, and on to his buyers
	var r := QuestLib.of(KIND)
	QuestLib.pay(ctx, self, int(r["relation"]), int(r["trustworthiness"]))
	succeed(ctx, "%s takes the %s and pays %d silver." % [giver.name, data["name"], roundi(reward)])


func status(ctx: QuestContext) -> String:
	return "%s — you carry %d of %d, %s" % [title, int(_have(ctx)), int(data["qty"]), QuestLib.time_left(ctx, deadline)]

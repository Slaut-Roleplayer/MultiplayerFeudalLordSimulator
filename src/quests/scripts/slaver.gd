extends Quest
## A slaver in a town has a client: he wants N people of a given people (women where his clan
## holds women as property, men where it holds men, either among equals) before a deadline,
## and pays above the going price. However you get them is your business: slaves or
## prisoners, bought, taken in battle or carried off from a settlement.

const KIND := "slaver"


static func offer(ctx: QuestContext, at: Market) -> Quest:
	if at.role != "town":
		return null
	var r := QuestLib.of(KIND)
	var house := QuestLib.home(ctx, at)
	if house == null:
		return null
	# a people living within reach
	var peoples := []
	var step := QuestLib.hex_px(ctx.sim)
	for m in ctx.sim.markets:
		if not m.ruined and m.pos.distance_to(at.pos) <= float(r["peoples_within_hexes"]) * step and not m.culture in peoples:
			peoples.append(m.culture)
	if peoples.is_empty():
		return null
	var people: String = peoples[ctx.rng.randi() % peoples.size()]
	var law := Gender.law(at.settlement.get("clan", ""))
	var want := "women" if law == "supramisogynistic" else ("men" if law == "amazonian" else "any")
	var n := ctx.rng.randi_range(int(r["count"][0]), int(r["count"][1]))
	var mer := ctx.sim.merchants_of(at.id)
	var each := roundf(mer.slave_going_price(want != "men") * float(r["premium"]))
	var q: Quest = load("res://src/quests/scripts/slaver.gd").new()
	q.giver = QuestLib.person(ctx, at.culture, false, ctx.rng.randi_range(30, 55), house)
	q.from_id = at.id
	q.to_id = at.id
	q.reward = each * n
	var adj: String = ctx.sim.units.rules["cultures"].get(people, {}).get("adjective", people)
	var who := "%s %s" % [adj, want] if want != "any" else "%s slaves, men or women" % adj
	q.data = {"people": people, "want": want, "n": n, "who": who}
	q.title = "%d %s for %s" % [n, who, q.giver.name]
	q.text = "%s, a slaver of %s, has a client who wants %d %s, delivered to him here within %d days. He pays %d a head, %d in all, however you come by them." % [
		q.giver.name, at.settlement["name"], n, who, int(r["days"]), roundi(each), roundi(q.reward)]
	return q


func on_accept(ctx: QuestContext) -> void:
	deadline = ctx.hours() + 24.0 * float(QuestLib.of(KIND)["days"])


## Does this slave or prisoner fit the order?
func _fits(culture: String, female: bool) -> bool:
	if culture != data["people"]:
		return false
	return data["want"] == "any" or (data["want"] == "women") == female


## How many of the band's slaves and prisoners fit.
func have(ctx: QuestContext) -> int:
	var n := 0
	for s in ctx.band.slaves:
		if _fits(s["culture"], s["female"]):
			n += 1
	for k in ctx.band.prisoners:
		var u := ctx.sim.units.unit(k)
		if not u.is_empty() and _fits(u["culture"], u["female"]):
			n += int(ctx.band.prisoners[k])
	return n


func actions(ctx: QuestContext) -> Array:
	var here := QuestLib.near(ctx, ctx.sim.market_of(to_id).pos, 1.0)
	var enough := have(ctx) >= int(data["n"])
	return [{"label": "Hand over %d" % int(data["n"]), "ok": here and enough, "do": func() -> void: _deliver(ctx)}]


func _deliver(ctx: QuestContext) -> void:
	var left := int(data["n"])
	for i in range(ctx.band.slaves.size() - 1, -1, -1):
		if left > 0 and _fits(ctx.band.slaves[i]["culture"], ctx.band.slaves[i]["female"]):
			ctx.band.slaves.remove_at(i)
			left -= 1
	for k in ctx.band.prisoners.keys():
		var u := ctx.sim.units.unit(k)
		if left > 0 and not u.is_empty() and _fits(u["culture"], u["female"]):
			var m := mini(left, int(ctx.band.prisoners[k]))
			ctx.band.prisoners[k] = int(ctx.band.prisoners[k]) - m
			if int(ctx.band.prisoners[k]) <= 0:
				ctx.band.prisoners.erase(k)
			left -= m
	QuestLib.pay(ctx, self, int(QuestLib.of(KIND)["relation"]), 0)
	succeed(ctx, "%s counts them and pays %d silver." % [giver.name, roundi(reward)])


func status(ctx: QuestContext) -> String:
	return "%s — you have %d of %d, %s" % [title, have(ctx), int(data["n"]), QuestLib.time_left(ctx, deadline)]

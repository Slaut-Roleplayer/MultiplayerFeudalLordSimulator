extends Quest
## A headman puts silver on a bandit band raiding near his settlement: break it (win a
## battle that leaves it fewer than broken_share of its men, or wipe it out), then come back
## for the bounty. By the band's size. If someone else breaks it first, the bounty is theirs.

const KIND := "bounty"


static func offer(ctx: QuestContext, at: Market) -> Quest:
	var r := QuestLib.of(KIND)
	var house := QuestLib.home(ctx, at)
	if house == null:
		return null
	var step := QuestLib.hex_px(ctx.sim)
	var band: Group = null
	for g in ctx.sim.groups:
		if g.kind == "bandits" and g.lair.distance_to(at.pos) <= float(r["within_hexes"]) * step:
			if band == null or g.lair.distance_to(at.pos) < band.lair.distance_to(at.pos):
				band = g
	if band == null:
		return null
	var q: Quest = load("res://src/quests/scripts/bounty.gd").new()
	q.giver = QuestLib.person(ctx, at.culture, ctx.rng.randf() < 0.3, ctx.rng.randi_range(35, 60), house)
	q.from_id = at.id
	q.to_id = at.id
	var men := band.fit_count()
	q.reward = roundf(float(r["base"]) + float(r["per_man"]) * men)
	q.data = {"band": band.id, "men": men, "name": band.name}
	q.title = "A bounty on %s" % band.name
	var hexes := roundi(band.lair.distance_to(at.pos) / step)
	q.text = "%s, who speaks for %s: \"%s, some %d of them, have their lair %d hexes from here and take what they like on our roads. Break them and come back: %d silver.\"" % [
		q.giver.name, at.settlement["name"], band.name, men, hexes, roundi(q.reward)]
	return q


func on_accept(ctx: QuestContext) -> void:
	deadline = ctx.hours() + 24.0 * float(QuestLib.of(KIND)["days"])
	data["broken"] = false


func on_battle(ctx: QuestContext, foe: Group, report: Dictionary) -> void:
	if foe.id != int(data["band"]) or data["broken"] or int(report.get("winner", -1)) != 0:
		return
	if foe in report.get("destroyed", []) or foe.fit_count() < int(data["men"]) * float(QuestLib.of(KIND)["broken_share"]):
		if ctx.sim.groups.has(foe):
			ctx.sim.groups.erase(foe) # the few left scatter
		data["broken"] = true
		ctx.tell("%s is broken. The bounty waits in %s." % [data["name"], QuestLib.place_name(ctx, to_id)])


func on_hour(ctx: QuestContext) -> void:
	if not data["broken"] and QuestLib.group(ctx, int(data["band"])) == null:
		state = "failed" # no blame: it wasn't his to finish
		ctx.tell("Someone else has done for %s: no bounty for you." % data["name"])


func on_arrive(ctx: QuestContext, settlement_id: int) -> void:
	if settlement_id == to_id and data["broken"]:
		var r := QuestLib.of(KIND)
		QuestLib.pay(ctx, self, int(r["relation"]), int(r["trustworthiness"]))
		succeed(ctx, "%s pays the bounty on %s: %d silver." % [giver.name, data["name"], roundi(reward)])


func status(ctx: QuestContext) -> String:
	if data.get("broken", false):
		return "%s — broken; collect in %s, %s" % [title, QuestLib.place_name(ctx, to_id), QuestLib.time_left(ctx, deadline)]
	var g := QuestLib.group(ctx, int(data["band"]))
	var men := g.fit_count() if g != null else 0
	return "%s — %d men left, %s" % [title, men, QuestLib.time_left(ctx, deadline)]

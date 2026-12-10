extends Quest
## Bring back the taken, in several forms (each offered only where the world allows it):
##   bandit_captives: bandits carried off some of a settlement's people; beat the band, take
##     the captives (spoils screen) and bring them home. Paid per head brought back.
##   lord_captives: a lord's army enslaved the settlement and holds its people; the same,
##     against an army.
##   kin_taken: bandits hold the giver's son or daughter; beat them and bring the child home.
##   ransom: the same, but the family pays: you carry their silver to the band and buy the
##     child back (or fight for the child and keep the silver). Bringing the child home is
##     paid; keeping their silver without bringing the child back costs dear in trust.
## Captives are carried as slaves marked with the settlement they came from (Slaves "from").

const KIND := "rescue"


static func offer(ctx: QuestContext, at: Market) -> Quest:
	var r := QuestLib.of(KIND)
	var house := QuestLib.home(ctx, at)
	if house == null:
		return null
	var step := QuestLib.hex_px(ctx.sim)
	var band: Group = null
	for g in ctx.sim.groups:
		if g.kind == "bandits" and g.lair.distance_to(at.pos) <= float(r["bandits_within_hexes"]) * step:
			if band == null or g.lair.distance_to(at.pos) < band.lair.distance_to(at.pos):
				band = g
	var holder: Group = null # a lord's army holding people carried off from here
	var held := 0
	for id in ctx.sim.armies:
		var a: Group = ctx.sim.armies[id]
		if not ctx.sim.groups.has(a):
			continue
		var n := 0
		for s in a.slaves:
			if int(s.get("from", -1)) == at.id:
				n += 1
		if n >= int(r["count"][0]) and n > held:
			holder = a
			held = n
	var can := []
	if holder != null:
		can.append("lord_captives")
	if band != null:
		can.append_array(["bandit_captives", "kin_taken"])
		if at.people >= 100:
			can.append("ransom")
	if can.is_empty():
		return null
	var variant: String = can[ctx.rng.randi() % can.size()]
	var q: Quest = load("res://src/quests/scripts/rescue.gd").new()
	q.giver = QuestLib.person(ctx, at.culture, ctx.rng.randf() < 0.45, ctx.rng.randi_range(35, 60), house)
	q.from_id = at.id
	q.to_id = at.id
	var place: String = at.settlement["name"]
	match variant:
		"bandit_captives", "lord_captives":
			var g := band if variant == "bandit_captives" else holder
			var n := ctx.rng.randi_range(int(r["count"][0]), int(r["count"][1])) if variant == "bandit_captives" else held
			var each := float(r["per_head"]) * (float(r["army_factor"]) if variant == "lord_captives" else 1.0)
			q.reward = roundf(each * n)
			q.data = {"variant": variant, "holder": g.id, "holder_name": g.name, "n": n, "each": each, "back": 0}
			q.title = "Bring %s's people home" % place
			var who := "%s's men" % g.leader().name if variant == "lord_captives" and g.leader() != null else g.name
			q.text = "%s of %s: \"%s carried off %d of our people. Take them back from %s and bring them home: %d silver a head.\"" % [
				q.giver.name, place, who, n, "that army" if variant == "lord_captives" else "the band", roundi(each)]
		"kin_taken", "ransom":
			var female := ctx.rng.randf() < 0.5
			var kin := QuestLib.person(ctx, at.culture, female, ctx.rng.randi_range(12, 22), house)
			var child := "daughter" if female else "son"
			q.reward = float(r["kin_reward"])
			var ransom := 0.0
			if variant == "ransom":
				ransom = roundf(ctx.rng.randf_range(float(r["ransom"][0]), float(r["ransom"][1])))
			q.data = {"variant": variant, "holder": band.id, "holder_name": band.name, "kin": kin.id, "kin_name": kin.name, "child": child, "ransom": ransom, "lair_near": QuestLib.nearest_place(ctx, band.lair).id}
			q.title = "%s's %s" % [q.giver.name, child]
			if variant == "kin_taken":
				q.text = "%s of %s: \"%s took my %s %s. Their lair is out past %s. Bring %s back to me and I will pay you %d silver.\"" % [
					q.giver.name, place, band.name, child, kin.name, QuestLib.place_name(ctx, q.data["lair_near"]), QuestLib.him(kin), roundi(q.reward)]
			else:
				q.text = "%s of %s: \"%s hold my %s %s and want %d silver for %s. Take it to them, out past %s, and bring %s home: %d silver for you on top.\"" % [
					q.giver.name, place, band.name, child, kin.name, roundi(ransom), QuestLib.him(kin), QuestLib.place_name(ctx, q.data["lair_near"]), QuestLib.him(kin), roundi(q.reward)]
	return q


func on_accept(ctx: QuestContext) -> void:
	var r := QuestLib.of(KIND)
	deadline = ctx.hours() + 24.0 * float(r["days"])
	var g := QuestLib.group(ctx, int(data["holder"]))
	var m := ctx.sim.market_of(from_id)
	match data["variant"]:
		"bandit_captives":
			# what the band took: people of this place, carried with the band
			var a: Array = Slaves.rules()["enslaved_age"]
			var n := mini(int(data["n"]), int(m.people))
			m.set_people(m.people - n)
			for i in n:
				g.slaves.append(Slaves.make(ctx.rng.randf() < 0.5, ctx.rng.randi_range(int(a[0]), int(a[1])), m.culture, from_id))
		"kin_taken", "ransom":
			ctx.sim.place(ctx.sim.character(int(data["kin"])), g)
			if data["variant"] == "ransom":
				ctx.band.gold += float(data["ransom"]) # their silver, in your keeping
				data["carrying"] = true


## The giver's child, if this quest has one.
func _kin(ctx: QuestContext) -> Hero:
	return ctx.sim.character(int(data.get("kin", 0))) if data.has("kin") else null


func _with_me(ctx: QuestContext, h: Hero) -> bool:
	return h != null and h.group_id == ctx.band.id


## The band's captives from this settlement.
func _mine(ctx: QuestContext) -> int:
	var n := 0
	for s in ctx.band.slaves:
		if int(s.get("from", -1)) == from_id:
			n += 1
	return n


func on_battle(ctx: QuestContext, foe: Group, report: Dictionary) -> void:
	if foe.id != int(data["holder"]) or int(report.get("winner", -1)) != 0:
		return
	var kin := _kin(ctx)
	if kin != null and kin.group_id == foe.id:
		ctx.sim.place(kin, ctx.band)
		ctx.tell("%s is free, and comes with you." % kin.name)


func on_hour(ctx: QuestContext) -> void:
	var kin := _kin(ctx)
	if kin == null:
		return
	if not kin.alive:
		state = "failed"
		ctx.tell("%s is dead." % kin.name)
		return
	# the band broken by someone else: the child makes for home alone
	if not _with_me(ctx, kin) and QuestLib.group(ctx, int(data["holder"])) == null and kin.group_id != int(data["holder"]):
		ctx.sim.place(kin, QuestLib.home(ctx, ctx.sim.market_of(from_id)))
		state = "failed" # no blame: someone else got there first
		var back := ""
		if data.get("carrying", false):
			ctx.band.gold -= minf(ctx.band.gold, float(data["ransom"]))
			data["carrying"] = false
			back = " You send the family's silver back to them."
		ctx.tell("%s is free without you, and has made for home.%s" % [kin.name, back])


func actions(ctx: QuestContext) -> Array:
	var out := []
	var home := QuestLib.near(ctx, ctx.sim.market_of(to_id).pos, 1.0)
	match data["variant"]:
		"bandit_captives", "lord_captives":
			var have := _mine(ctx)
			out.append({"label": "Bring %d home" % have, "ok": home and have > 0, "do": func() -> void: _bring_home(ctx)})
		"ransom":
			var g := QuestLib.group(ctx, int(data["holder"]))
			var kin := _kin(ctx)
			var there := g != null and QuestLib.near(ctx, g.pos, 1.0) and kin != null and kin.group_id == g.id
			out.append({"label": "Pay the ransom (%d)" % roundi(float(data["ransom"])), "ok": there and ctx.band.gold >= float(data["ransom"]), "do": func() -> void: _pay_ransom(ctx, g)})
	return out


func _bring_home(ctx: QuestContext) -> void:
	var m := ctx.sim.market_of(from_id)
	var n := 0
	for i in range(ctx.band.slaves.size() - 1, -1, -1):
		if int(ctx.band.slaves[i].get("from", -1)) == from_id:
			ctx.band.slaves.remove_at(i)
			n += 1
	m.set_people(m.people + n)
	data["back"] = int(data["back"]) + n
	var pay := float(data["each"]) * n
	ctx.band.gold += pay
	var r := QuestLib.of(KIND)
	if giver != null:
		Reputation.add_relation(ctx.player, giver.id, int(r["relation_per_head"]) * n)
	if int(data["back"]) >= int(data["n"]):
		if giver != null:
			Reputation.add_trustworthiness(ctx.player, giver.culture, int(r["trustworthiness"]))
		succeed(ctx, "%d more of %s's people are home: %d silver. All of them are back." % [n, m.settlement["name"], roundi(pay)])
	else:
		ctx.tell("%d of %s's people are home: %d silver. %d still missing." % [n, m.settlement["name"], roundi(pay), int(data["n"]) - int(data["back"])])


func _pay_ransom(ctx: QuestContext, g: Group) -> void:
	var ransom := float(data["ransom"])
	ctx.band.gold -= ransom
	g.gold += ransom
	data["carrying"] = false
	var kin := _kin(ctx)
	ctx.sim.place(kin, ctx.band)
	ctx.tell("%s count the silver and let %s go." % [g.name, kin.name])


func on_arrive(ctx: QuestContext, settlement_id: int) -> void:
	if settlement_id != to_id:
		return
	var kin := _kin(ctx)
	if kin != null and _with_me(ctx, kin):
		ctx.sim.place(kin, QuestLib.home(ctx, ctx.sim.market_of(from_id)))
		var r := QuestLib.of(KIND)
		var extra := ""
		if data.get("carrying", false):
			# freed by the sword: the family's silver goes back to them
			ctx.band.gold -= minf(ctx.band.gold, float(data["ransom"]))
			extra = " You give back the ransom you didn't need."
		QuestLib.pay(ctx, self, int(r["relation"]), int(r["trustworthiness"]))
		succeed(ctx, "%s is home. %s pays you %d silver.%s" % [kin.name, giver.name, roundi(reward), extra])


## The family's ransom never came back to them.
func _keep_ransom(ctx: QuestContext) -> void:
	var r := QuestLib.of(KIND)
	QuestLib.blame(ctx, self, int(r["ransom_kept_relation"]), int(r["ransom_kept_trustworthiness"]))
	ctx.tell("%s's family will not forget the %d silver you kept." % [giver.name, roundi(float(data["ransom"]))])


func on_late(ctx: QuestContext) -> void:
	_end_badly(ctx, "Too late")


func on_abandon(ctx: QuestContext) -> void:
	_end_badly(ctx, "You gave up")


func _end_badly(ctx: QuestContext, why: String) -> void:
	var kin := _kin(ctx)
	if kin != null and _with_me(ctx, kin):
		ctx.sim.place(kin, QuestLib.home(ctx, ctx.sim.market_of(from_id))) # makes the last of the way alone
	if data.get("carrying", false):
		_keep_ransom(ctx)
	fail(ctx, "%s: %s." % [why, title])


func status(ctx: QuestContext) -> String:
	match data["variant"]:
		"bandit_captives", "lord_captives":
			return "%s — %d of %d home, %d with you, %s" % [title, int(data["back"]), int(data["n"]), _mine(ctx), QuestLib.time_left(ctx, deadline)]
		_:
			var kin := _kin(ctx)
			var where := "with you" if _with_me(ctx, kin) else "held by %s, out past %s" % [data["holder_name"], QuestLib.place_name(ctx, int(data["lair_near"]))]
			return "%s — %s %s, %s" % [title, data["kin_name"], where, QuestLib.time_left(ctx, deadline)]

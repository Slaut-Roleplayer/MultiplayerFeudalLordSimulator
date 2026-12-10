extends SceneTree
## Quests: the board finds the quest scripts; a merchant's son taken to another town; a
## caravan guarded to its destination; rewards by distance; failure when late or away; a
## slaver's order; a bandit bounty; goods fetched; a message to a lord; the taken brought
## back (captives, a child, a ransom); men for a garrison; settlers escorted.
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
	# a slaver's order
	var sq: Quest = null
	var st: Market = null
	for m in sim.markets:
		if m.role == "town":
			sq = board.kinds["slaver"].offer(ctx, m)
			if sq != null:
				st = m
				break
	check(sq != null, "a slaver has an order")
	if sq != null:
		sq.kind = "slaver"
		print(sq.text)
		board.accept(sq)
		band.pos = st.pos + Vector2(500, 0)
		band.slaves.clear()
		check(not sq.actions(ctx)[0]["ok"], "nothing to hand over yet")
		var fem: bool = sq.data["want"] != "men"
		for i in int(sq.data["n"]) + 1:
			band.slaves.append(Slaves.make(fem, 20, sq.data["people"]))
		band.slaves.append(Slaves.make(fem, 20, "nobody"))
		check(not sq.actions(ctx)[0]["ok"], "not until you are in his town")
		band.pos = st.pos
		check(sq.actions(ctx)[0]["ok"], "there, with enough of them, you can hand them over")
		var gold := band.gold
		sq.actions(ctx)[0]["do"].call()
		board.tidy()
		check(sq.state == "done" and band.gold == gold + sq.reward and band.slaves.size() == 2, "paid; the others stay yours")

	# --- a bounty on a bandit band
	var bq := _find(board, ctx, "bounty")
	check(bq != null, "a bounty somewhere")
	if bq != null:
		print(bq.text)
		board.accept(bq)
		var bandits := QuestLib.group(ctx, int(bq.data["band"]))
		sim.groups.erase(bandits) # beaten to the last man
		board.battle(bandits, {"winner": 0, "destroyed": [bandits]})
		check(bq.state == "active" and bq.data["broken"], "broken: the bounty waits")
		var g1 := band.gold
		board.arrived(bq.to_id)
		check(bq.state == "done" and band.gold == g1 + bq.reward, "the bounty paid back in his settlement")
	var bq2 := _find(board, ctx, "bounty")
	if bq2 != null:
		board.accept(bq2)
		sim.groups.erase(QuestLib.group(ctx, int(bq2.data["band"])))
		board.advance_now()
		check(bq2.state == "failed", "someone else broke the band: no bounty")

	# --- goods fetched
	var fq := _find(board, ctx, "fetch_goods")
	check(fq != null, "a merchant wants goods somewhere")
	if fq != null:
		print(fq.text)
		board.accept(fq)
		band.pos = sim.market_of(fq.to_id).pos
		check(not fq.actions(ctx)[0]["ok"], "not without the goods")
		band.cargo[int(fq.data["good"])] = float(fq.data["qty"]) + 2.0
		check(fq.actions(ctx)[0]["ok"], "with them, in his town")
		var g2 := band.gold
		fq.actions(ctx)[0]["do"].call()
		board.tidy()
		check(fq.state == "done" and band.gold == g2 + fq.reward and band.cargo[int(fq.data["good"])] == 2.0, "handed over and paid")

	# --- a message to a lord
	var mq := _find(board, ctx, "message")
	check(mq != null, "a message for a lord somewhere")
	if mq != null:
		print(mq.text)
		var g3 := band.gold
		band.pos = sim.market_of(mq.from_id).pos
		board.accept(mq)
		check(band.gold == g3 + floorf(mq.reward * 0.5), "half paid on taking it")
		var army: Group = sim.armies[int(mq.data["lord"])]
		band.pos = army.pos
		board.advance_now()
		check(mq.state == "done" and is_equal_approx(band.gold, g3 + mq.reward), "the rest when the lord has it")
	var mq2 := _find(board, ctx, "message")
	if mq2 != null:
		board.accept(mq2)
		var t0 := Reputation.trustworthiness(me, mq2.giver.culture)
		board.abandon(mq2)
		check(Reputation.trustworthiness(me, mq2.giver.culture) < t0, "a message given up: trusted less")

	# --- the taken brought back
	var rq := _find(board, ctx, "rescue", "bandit_captives")
	check(rq != null, "bandits have carried off someone's people")
	if rq != null:
		print(rq.text)
		var home := sim.market_of(rq.to_id)
		var p0 := home.people
		board.accept(rq)
		var holder := QuestLib.group(ctx, int(rq.data["holder"]))
		var n := int(rq.data["n"])
		check(home.people == p0 - n and holder.slaves.size() >= n, "the band holds them")
		var loot := sim.loot_of(holder, true)
		check(int(loot["slaves"]) == holder.slaves.size(), "beaten, their captives can be taken")
		band.slaves.clear()
		sim.take_loot(band, holder, {"slaves": loot["slaves"]})
		band.pos = home.pos
		var g4 := band.gold
		rq.actions(ctx)[0]["do"].call()
		board.tidy()
		check(rq.state == "done" and home.people == p0 and band.gold == g4 + rq.reward, "brought home: paid per head, the village whole again")
	var kq := _find(board, ctx, "rescue", "kin_taken")
	check(kq != null, "bandits hold someone's child")
	if kq != null:
		print(kq.text)
		board.accept(kq)
		var kin := sim.character(int(kq.data["kin"]))
		var holder2 := QuestLib.group(ctx, int(kq.data["holder"]))
		check(kin.group_id == holder2.id, "held by the band")
		board.battle(holder2, {"winner": 0, "destroyed": []})
		check(kin.group_id == band.id, "freed by beating them")
		board.arrived(kq.to_id)
		check(kq.state == "done" and kin.group_id == QuestLib.home(ctx, sim.market_of(kq.to_id)).id, "home, and paid")
	var xq := _find(board, ctx, "rescue", "ransom")
	check(xq != null, "a family pays a ransom")
	if xq != null:
		print(xq.text)
		var g5 := band.gold
		board.accept(xq)
		check(band.gold == g5 + float(xq.data["ransom"]), "you carry their silver")
		var holder3 := QuestLib.group(ctx, int(xq.data["holder"]))
		band.pos = holder3.pos
		var pay: Dictionary = xq.actions(ctx)[0]
		check(pay["ok"], "at the band, you can pay")
		pay["do"].call()
		check(sim.character(int(xq.data["kin"])).group_id == band.id, "ransomed")
		board.arrived(xq.to_id)
		check(xq.state == "done" and band.gold == g5 + xq.reward, "home: the fee, the ransom spent")
	var xq2 := _find(board, ctx, "rescue", "ransom")
	if xq2 != null:
		board.accept(xq2)
		var t1 := Reputation.trustworthiness(me, xq2.giver.culture)
		board.abandon(xq2)
		check(Reputation.trustworthiness(me, xq2.giver.culture) <= t1 - 10, "keeping a family's ransom costs dear in trust")

	# --- men for a garrison
	var gq := _find(board, ctx, "garrison_men")
	check(gq != null, "a lord wants men for his garrison")
	if gq != null:
		print(gq.text)
		board.accept(gq)
		var key := UnitDB.make_key("torc", gq.data["type"], gq.data["mounted"], true, sim.units.rules["ranks"][int(gq.data["rank"]) + 1]["name"])
		band.add_men(sim.units, key, int(gq.data["n"]) + 1)
		band.pos = sim.market_of(gq.to_id).pos
		var gar: Group = sim.garrisons[gq.to_id]
		var before := gar.troop_count()
		check(gq.actions(ctx)[0]["ok"], "with enough men of that kind or better")
		gq.actions(ctx)[0]["do"].call()
		board.tidy()
		check(gq.state == "done" and gar.troop_count() == before + int(gq.data["n"]) and band.fit(key) == 1, "they join the garrison")

	# --- settlers escorted
	var sq2 := _find(board, ctx, "settlers")
	check(sq2 != null, "settlers wait for an escort")
	if sq2 != null:
		print(sq2.text)
		var count0 := sim.markets.size()
		board.accept(sq2)
		var col := QuestLib.group(ctx, int(sq2.data["group"]))
		var at0 := col.pos
		band.pos = col.pos + Vector2(5000, 0)
		board.advance_now()
		for h in 12:
			sim.advance(1.0)
			board.advance()
		check(col.pos == at0, "without you they wait")
		for h in 24 * 80:
			var c := QuestLib.group(ctx, int(sq2.data["group"]))
			if c != null:
				band.pos = c.pos
			board.advance()
			sim.advance(1.0)
			board.advance()
			if sq2.state != "active":
				break
		print("settlers: %s (%s)" % [sq2.state, said[-1]])
		check(sq2.state == "done" and sim.markets.size() == count0 + 1 and sim.markets[-1].settlement["name"].begins_with(sq2.giver.name), "with you, they found a village named for their leader")

	# slave prices follow the market's clan law
	var dear := {}
	for m in sim.markets:
		if m.role != "town":
			continue
		var law := Gender.law(m.settlement.get("clan", ""))
		var mer := sim.merchants_of(m.id)
		var s := Slaves.make(true, 20, m.culture)
		dear[law] = mer.price_of_slave(s) / maxf(1.0, mer.price_of_slave(Slaves.make(false, 20, m.culture)))
	print("women's price over men's by law: %s" % str(dear))
	check(dear.get("supramisogynistic", 0.0) > dear.get("amazonian", 99.0), "women dearer where women are property, men where men are")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


## An offer of a kind from somewhere (of a variant, for quests that have them).
func _find(board: QuestBoard, ctx: QuestContext, kind: String, variant := "") -> Quest:
	var ms := ctx.sim.markets.duplicate()
	for tries in 6:
		for m in ms:
			if m.ruined:
				continue
			var q: Quest = board.kinds[kind].offer(ctx, m)
			if q != null and (variant == "" or q.data.get("variant", "") == variant):
				q.kind = kind
				return q
	return null


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

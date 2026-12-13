extends SceneTree
## Real-time battles (RTSim), run without a screen: the hero fights on his own (hero_ai).
##   godot --headless --script res://tests/test_realtime.gd

const Overlap := preload("res://tests/rt_overlap.gd")
const Armies := preload("res://tests/rt_armies.gd")

var failures := 0


func _init() -> void:
	var w := WorldData.load_default()
	var units := UnitDB.load_default()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4

	# an even fight between two warbands: it ends, and the numbers add up
	var a := _band(units, rng, "warband", 60, "Ours")
	var b := _band(units, rng, "warband", 60, "Theirs")
	var a0 := a.fit_count()
	var b0 := b.fit_count()
	var me := Hero.new()
	me.equipment["weapon"] = UnitDB.item_key("melee", "sword", 2, 1)
	var sim := _run(a, b, units, w, rng, me)
	var rep := sim.report
	print("even fight: winner %d after %.0f s; lost %s, wounded %s; %s" % [rep["winner"], sim.time, rep["lost"], rep["wounded"], rep["log"][-1]])
	check(sim.state == "done", "the battle ends")
	check(a.troop_count() + int(rep["lost"][0]) - int(rep["wounded"][0]) == a0 and b.troop_count() + int(rep["lost"][1]) - int(rep["wounded"][1]) == b0, "every fallen man is counted: dead taken from the group, wounded kept")

	# quality: 40 elite riders in steel against 400 levies
	var riders := Group.new()
	riders.name = "Riders"
	riders.morale = 70.0
	var k := UnitDB.make_key("torc", "fighter", true, true, "elite")
	riders.add_men(units, k, 40, {UnitDB.item_key("melee", "sword", 4, 3): 1, UnitDB.item_key("heavy", "armour", 4, 3): 1, units.shield(): 1, UnitDB.horse(3): 1})
	var levy := _band(units, rng, "levy", 400, "Levy")
	levy.morale = 25.0
	var s2 := _run(riders, levy, units, w, rng, null)
	print("40 elite riders vs 400 levies: winner %d after %.0f s, riders lost %d, levies lost %d" % [s2.report["winner"], s2.time, s2.report["lost"][0], s2.report["lost"][1]])
	check(s2.report["winner"] == 0, "the riders win")
	check(int(s2.report["lost"][0]) <= 12, "losing few")

	# the field: the bigger army fields more, not ten times more; nobody comes in mid-clash
	var most := int(RTSim.rules()["max_on_field"])
	var caps := RTSim.field_caps(300, 3000)
	print("300 against 3000 field %s" % [caps])
	check(int(caps[0]) + int(caps[1]) <= most and int(caps[1]) > int(caps[0]) and int(caps[1]) < int(caps[0]) * 10, "the bigger army fields more, not in proportion")
	var c2 := RTSim.field_caps(20, 3000)
	check(int(c2[0]) == 20 and int(c2[0]) + int(c2[1]) == most, "a small band fields all, the rest of the field goes to the other")
	var big_a := _band(units, rng, "warband", 400, "Big")
	var big_b := _band(units, rng, "levy", 900, "Bigger")
	var s3 := RTSim.new()
	big_a.pos = Vector2(1000, 1000)
	big_b.pos = big_a.pos
	s3.setup(big_a, big_b, units, w, rng, null)
	s3.hero_ai = true
	var on0 := s3.soldiers.size()
	var grew := false
	var t0 := Time.get_ticks_msec()
	for i in 90 * 30:
		var before := s3.soldiers.filter(func(m: RTSoldier) -> bool: return m.active()).size()
		s3.step(1.0 / 30.0)
		if s3.soldiers.filter(func(m: RTSoldier) -> bool: return m.active()).size() > before:
			grew = true
		if s3.state == "done":
			break
	print("big clash: %d men on the field; %.1f ms a step" % [on0, float(Time.get_ticks_msec() - t0) / maxf(1.0, s3.time * 30.0)])
	check(on0 <= most and not grew, "the cap holds and nobody comes in mid-clash")

	# a whole battle, clash after clash: it ends, and the numbers add up
	var ba := _band(units, rng, "warband", 60, "Few")
	var bb := _band(units, rng, "levy", 200, "Many")
	ba.pos = Vector2(1000, 1000)
	bb.pos = ba.pos
	var a1 := ba.fit_count()
	var b1 := bb.fit_count()
	var rb := RTBattle.new()
	rb.setup(ba, bb, units, w, rng, null)
	rb.run_out(true, 500.0, 3)
	var rr := rb.report
	print("60 against 200: %d clashes, winner %d; lost %s, wounded %s" % [rb.clashes, rr["winner"], rr["lost"], rr["wounded"]])
	check(rb.state == "done" and rb.clashes >= 1, "the battle ends")
	check(ba.troop_count() + int(rr["lost"][0]) - int(rr["wounded"][0]) == a1 and bb.troop_count() + int(rr["lost"][1]) - int(rr["wounded"][1]) == b1, "every man fallen in any clash or the rout is counted")

	# who commands the enemy: a riders' army gets the riders' general, else the leader's traits
	var gen: Dictionary = RTSim.rules()["generals"]
	var ha := UnitDB.make_key("ulus", "archer", true, false, "seasoned")
	var foot := UnitDB.make_key("ulus", "spearman", false, true, "seasoned")
	check(RTCommanders.for_army(units, {ha: 80, foot: 20}, null) == int(gen["riders"]["commander"]), "a riders' army gets the riders' general")
	var lord := Hero.new()
	lord.traits = ["patient", "paranoid", "brave"]
	check(RTCommanders.for_army(units, {foot: 100}, lord) == 17, "a patient, wary lord defends")
	lord.traits = ["brave"]
	check(RTCommanders.for_army(units, {foot: 100}, lord) == 20, "a brave lord attacks")
	lord.traits = []
	check(RTCommanders.for_army(units, {foot: 100}, lord) == int(gen["default"]), "no telling traits: the default")

	# the ground
	var fsz := Vector2(1800, 1100)
	var g1 := BattleTerrain.make("forest", false, fsz, 99)
	var g2 := BattleTerrain.make("forest", false, fsz, 99)
	check(g1.height == g2.height and g1.trees == g2.trees, "the same place gives the same field")
	for kd in ["plain", "forest", "dunes", "marsh"]:
		var gk := BattleTerrain.make(kd, false, fsz, 7)
		var sm := gk.summary()
		var want := float(BattleTerrain.fields()["kinds"][kd].get("trees", 0.0))
		print("%s: %.0f%% wooded, %.1f m of relief" % [kd, sm["woods"] * 100.0, sm["relief"]])
		check(absf(float(sm["woods"]) - want) < 0.03, "%s is wooded as its kind says" % kd)
	var lone_f := BattleTerrain.make("plain", false, fsz, 7)
	var lone_ok := lone_f.lone.size() > 0
	for i in lone_f.lone:
		lone_ok = lone_ok and (lone_f.trees[i] == 1)
	check(lone_ok, "lone trees stand on open ground, each a wooded cell")
	# gullies: somewhere the ground lies well below the ground 20 m either side of it
	var gully := false
	for y in range(4, lone_f.rows - 4):
		for x in range(4, lone_f.cols - 4):
			var e := lone_f.height[y * lone_f.cols + x]
			if lone_f.height[y * lone_f.cols + x - 4] - e > 1.0 and lone_f.height[y * lone_f.cols + x + 4] - e > 1.0:
				gully = true
	check(gully, "gullies are cut into the plain")
	# a hill between two men hides them from each other; height lengthens a bow's reach
	var hill := BattleTerrain.make("plain", false, fsz, 3)
	hill.trees.fill(0)
	hill.height.fill(0.0)
	for y in hill.rows:
		for x in hill.cols:
			var d := Vector2(x, y).distance_to(Vector2(90, 55))
			hill.height[y * hill.cols + x] = maxf(0.0, 20.0 - d * 0.8)
	# the hill: 20 m high at (450, 275), 125 m around
	check(not hill.sees(Vector2(300, 275), Vector2(600, 275), 1.8, 1.8), "a hill hides men behind it")
	check(hill.sees(Vector2(450, 275), Vector2(600, 275), 1.8, 1.8), "from its top they are seen")
	var sim5 := RTSim.new()
	var ta := _band(units, rng, "militia", 40, "A")
	var tb := _band(units, rng, "militia", 40, "B")
	ta.pos = Vector2(1000, 1000)
	tb.pos = ta.pos
	sim5.field_kind = "steppe"
	sim5.setup(ta, tb, units, w, rng, null)
	sim5.ground = hill
	var up := RTSoldier.new()
	up.shot = 180.0
	up.pos = Vector2(450, 275)
	var down := RTSoldier.new()
	down.pos = Vector2(600, 275)
	check(sim5.range_of(up, down) > 180.0 and sim5.range_of(down, up) < 180.0, "higher ground, longer reach")
	# fog of war: the player sees an enemy behind the hill only from its top
	var watcher := RTSoldier.new()
	watcher.side = 0
	watcher.pos = Vector2(300, 275)
	var hidden := RTSoldier.new()
	hidden.side = 1
	hidden.pos = Vector2(600, 275)
	var shown := RTSoldier.new()
	shown.side = 1
	shown.pos = Vector2(450, 275)
	sim5.soldiers = [watcher, hidden, shown]
	sim5.hero = null
	sim5.time = 10.0
	sim5._look_tick = 0.0
	sim5._look(0.5)
	check(not sim5.seen(hidden) and sim5.seen(shown), "the enemy behind a hill is hidden, the one on it seen")
	# trees stop most arrows
	var hit_open := _volley(sim5, units, false)
	var hit_woods := _volley(sim5, units, true)
	print("arrows that reach their mark: %d in the open, %d through 65 m of woods before it" % [hit_open, hit_woods])
	check(hit_woods < hit_open * 0.4, "trees stop most arrows")
	# arrows fly: they fall short and long of the mark, over the archers' own front rank
	var fl := BattleTerrain.make("steppe", false, sim5.field, 1)
	fl.height.fill(0.0)
	fl.trees.fill(0)
	sim5.ground = fl
	sim5.arrows.clear()
	sim5.landed.clear()
	var front := RTSoldier.new()
	front.side = 0
	front.pos = Vector2(255, 550) # 5 m in front of the archer, in the way
	front.hp = 1.0e9
	sim5.soldiers = [front]
	var mark := RTSoldier.new()
	mark.side = 1
	mark.pos = Vector2(400, 550)
	for i in 200:
		var bow := RTSoldier.new()
		bow.side = 0
		bow.shot = 180.0
		bow.ammo = 1
		bow.atk = 5.0
		bow.pos = Vector2(250, 550)
		sim5._shoot(bow, mark)
	for st in 30 * 8:
		sim5._rehash()
		sim5._arrows_step(1.0 / 30.0)
	var short := 0
	var long := 0
	for l in sim5.landed:
		if l.x < 400.0:
			short += 1
		else:
			long += 1
	print("200 arrows at a mark 150 m off: %d fall short of it, %d past it; the man 5 m ahead of the archer hit %d times" % [short, long, 0 if front.hit_at < 0.0 else 1])
	check(short > 30 and long > 30, "arrows fall short and long")
	check(front.hit_at < 0.0, "arrows go over the archers' own front rank")
	# but a friend by the mark is hit now and then
	sim5.arrows.clear()
	var friend := RTSoldier.new()
	friend.side = 0
	friend.pos = Vector2(401, 550.6)
	friend.hp = 1.0e9
	sim5.soldiers = [friend]
	var friend_hits := 0
	for i in 300:
		var bow := RTSoldier.new()
		bow.side = 0
		bow.shot = 180.0
		bow.ammo = 1
		bow.atk = 5.0
		bow.pos = Vector2(250, 550)
		sim5._shoot(bow, mark)
		var before := friend.hp
		for st in 30 * 5:
			sim5._rehash()
			sim5._arrows_step(1.0 / 30.0)
		if friend.hp < before:
			friend_hits += 1
	print("300 arrows at a man with a friend beside him: the friend hit %d times" % friend_hits)
	check(friend_hits > 0, "arrows strike whoever stands where they fall, friends too")

	# slopes and woods slow men
	sim5.ground = hill
	var walker := RTSoldier.new()
	walker.pos = Vector2(350, 275)
	var climbing := sim5.ground_speed(walker, Vector2.RIGHT)
	var going_down := sim5.ground_speed(walker, Vector2.LEFT)
	check(climbing < 1.0 and going_down >= 1.0, "up a slope slower, down it not")
	hill.trees.fill(1)
	walker.mounted = true
	check(sim5.ground_speed(walker, Vector2.DOWN) < 0.5, "riders crawl through woods")

	# orders and formations
	var s4 := RTSim.new()
	var oa := _band(units, rng, "warband", 30, "A")
	var ob := _band(units, rng, "warband", 30, "B")
	oa.pos = Vector2(1000, 1000)
	ob.pos = oa.pos
	s4.field_kind = "steppe"
	s4.field_river = 0
	s4.setup(oa, ob, units, w, rng, null)
	var goal := s4._home(0, "infantry") + Vector2(40, -30)
	s4.commanders = [null, null]
	s4.order(0, ["infantry"], "move", goal)
	s4.formation(0, ["infantry"], "square")
	for i in 30 * 30:
		s4.step(1.0 / 30.0)
	var c := s4._centre(0, "infantry", Vector2.ZERO)
	print("after 30 s the infantry's centre is %.1f m from where it was sent" % c.distance_to(goal))
	check(c.distance_to(goal) < 8.0, "a group moves where it is told")
	var line := s4.shape("line", 10, Vector2.ZERO, Vector2.RIGHT)
	var wedge := s4.shape("wedge", 10, Vector2.ZERO, Vector2.RIGHT)
	check(line.size() == 10 and wedge.size() == 10 and line[0] != wedge[0], "formations place every man")
	# on the battle map the hero guards himself: he stays put and strikes whoever comes in reach
	var gsim := RTSim.new()
	var ga := _band(units, rng, "militia", 10, "A")
	var gb := _band(units, rng, "militia", 10, "B")
	ga.pos = Vector2(1000, 1000)
	gb.pos = ga.pos
	var gme := Hero.new()
	gme.equipment["weapon"] = UnitDB.item_key("melee", "sword", 2, 1)
	gsim.setup(ga, gb, units, w, rng, gme)
	gsim.hero_guard = true
	var foe_m: RTSoldier = null
	for m in gsim.soldiers:
		if m.side == 1:
			foe_m = m
			break
	foe_m.pos = gsim.hero.pos + Vector2(1.0, 0.0)
	var stand := gsim.hero.pos
	gsim.hero_move = Vector2(1, 0) # what the keys said before the switch: ignored on the map
	for m in gsim.soldiers:
		if m != gsim.hero and m != foe_m:
			m.gone = true # only the two of them
	gsim._rehash()
	gsim._hero_step(gsim.hero, 1.0 / 30.0)
	check(gsim.hero.pos == stand and gsim.hero.cooldown > 0.0 and gsim.hero_aim == foe_m.pos, "on the battle map the hero stands and strikes whoever comes")
	# the archer screen (version 21): with more archers, they go forward loose, the infantry
	# behind them; it never gives ground
	var asim: RTSim = Armies.make(units, w, 2000, false, ["archers", "random"], false, "plain")
	asim.commanders = [RTCommanders.make(21), RTCommanders.make(20)]
	var inf_x := []
	var ahead_ok := true
	for st_i in 30 * 120:
		asim.step(1.0 / 30.0)
		if st_i % 150 == 149:
			var ai: Dictionary = asim.group_info(0, "infantry")
			var am: Dictionary = asim.group_info(0, "missile")
			inf_x.append((ai["centre"] as Vector2).x)
			if asim.time > 40.0 and asim.time < 80.0:
				ahead_ok = ahead_ok and (am["centre"] as Vector2).x > (ai["centre"] as Vector2).x and asim.orders[0]["missile"]["formation"] == "loose"
	var never_back := true
	for n in range(1, inf_x.size()):
		never_back = never_back and float(inf_x[n]) >= float(inf_x[n - 1]) - 15.0
	check(ahead_ok, "the screen: archers loose, ahead of the infantry")
	check(never_back, "the screen's infantry never gives ground")
	# bodies: a man on foot and a horse are boxes; overlapping boxes are pushed apart
	var hb := Vector2(1.2, 0.375)
	var fb := Vector2(0.175, 0.275)
	check(RTSim._box_push(Vector2(1.0, 0.0), Vector2.RIGHT, hb, Vector2.RIGHT, fb).x > 0.0, "a man 1 m before a horse's middle stands inside its length: pushed out")
	check(RTSim._box_push(Vector2(0.0, 2.0), Vector2.RIGHT, hb, Vector2.RIGHT, fb) == Vector2.ZERO, "2 m to its side he is clear")
	check(RTSim._box_entry(Vector2(0, -5), Vector2(0, 5), Vector2.ZERO, Vector2.RIGHT, hb) > 0.4 and RTSim._box_entry(Vector2(5, -5), Vector2(5, 5), Vector2.ZERO, Vector2.RIGHT, hb) < 0.0, "an arrow across a horse's flank strikes it, one past its nose does not")
	# a horse killed under its rider: he is thrown, and fights on foot
	var hsim: RTSim = Armies.make(units, w, 1000, true, ["random", "random"], false, "plain")
	var rider: RTSoldier = null
	for m in hsim.soldiers:
		if m.mounted and m != hsim.hero:
			rider = m
			break
	if rider != null:
		var hp0 := rider.hp
		hsim._hurt_horse(rider, 10000.0, "infantry", "arrow")
		var fell := false
		for e in hsim.events:
			fell = fell or e["kind"] == "horse_fall"
		check(not rider.mounted and rider.alive and rider.hp == hp0 and rider.stun > 0.0 and fell and hsim.horses_lost[rider.side] == 1, "his horse killed, the rider is thrown, unhurt, on foot")
		check(rider.speed == float(hsim.r["speed"]["foot"]), "and goes at a man's pace")
	# places in a formation go to men without crossing: the men on the left keep the left
	var men_l: Array[RTSoldier] = []
	for i in 6:
		var m := RTSoldier.new()
		m.pos = Vector2(0.0, 10.0 - i * 4.0) # a column, top to bottom
		men_l.append(m)
	var places := hsim.shape("line", 6, Vector2(0, 0), Vector2.RIGHT)
	hsim._assign(men_l, places, Vector2.RIGHT)
	var kept := true
	for i in 5:
		kept = kept and men_l[i].slot.y > men_l[i + 1].slot.y
	check(kept, "men take their places in the order they stand")
	# the crush: no two men stand inside each other by more than 0.3 m, through a whole battle
	var osim: RTSim = Armies.make(units, w, 1000, true, ["random", "random"], false, "plain")
	osim.commanders = [RTCommanders.make(20), RTCommanders.make(14)]
	var worst := 0.0
	for st_i in 30 * 330:
		osim.step(1.0 / 30.0)
		if st_i % 300 == 299:
			worst = maxf(worst, Overlap.overlaps(osim)[1])
		if osim.state == "done":
			break
	print("worst overlap %.2f m, horses killed %s" % [worst, osim.horses_lost])
	check(worst < 0.3, "men don't stand inside each other")
	# the hero's blow lands only on what his weapon meets on its way
	for case in ["front", "behind", "friend"]:
		var bs: RTSim = Armies.make(units, w, 1000, true, ["random", "random"], false, "plain")
		var hero_m: RTSoldier = null
		var foe: RTSoldier = null
		var pal: RTSoldier = null
		for m in bs.soldiers:
			if m.active() and not m.mounted:
				if m.side == 0 and m.weapon == "melee":
					if hero_m == null:
						hero_m = m
					elif pal == null:
						pal = m
				elif m.side == 1 and foe == null:
					foe = m
		bs.hero = hero_m
		bs.hero_ai = false
		hero_m.pos = Vector2(60, 60)
		hero_m.cooldown = 0.0
		var ahead := Vector2.RIGHT
		foe.pos = hero_m.pos + (ahead if case != "behind" else -ahead) * 1.2
		foe.stun = 30.0
		pal.pos = Vector2(300, 300) if case != "friend" else hero_m.pos + ahead * 0.6
		pal.stun = 30.0
		bs.hero_aim = hero_m.pos + ahead * 5.0
		bs.hero_attack = true
		bs.step(1.0 / 30.0)
		bs.hero_attack = false
		for i in 30:
			bs.hero_aim = hero_m.pos + ahead * 5.0
			bs.step(1.0 / 30.0)
		var struck := bs.last_struck == foe
		check(struck == (case == "front"), "a sword stroke, enemy %s: %s" % [case, "struck" if struck else "untouched"])
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func _band(units: UnitDB, rng: RandomNumberGenerator, template: String, n: int, name: String) -> Group:
	var g := Group.new()
	g.name = name
	g.morale = 50.0
	units.raise_into(g, rng, "torc", template, n)
	return g


func _run(a: Group, b: Group, units: UnitDB, w: WorldData, rng: RandomNumberGenerator, me: Hero) -> RTSim:
	var s := RTSim.new()
	a.pos = Vector2(1000, 1000)
	b.pos = a.pos
	s.setup(a, b, units, w, rng, me)
	s.hero_ai = true
	for i in 30 * 600:
		s.step(1.0 / 30.0)
		if s.state == "done":
			break
	return s


## Arrows shot across a flat field, through 150 px of woods or not: how many land.
func _volley(sim: RTSim, units: UnitDB, woods: bool) -> int:
	var g := BattleTerrain.make("steppe", false, sim.field, 1)
	g.height.fill(0.0)
	g.trees.fill(0)
	if woods:
		# a wood in front of the rank, where the arrows come down
		for y in g.rows:
			for x in range(70, 83):
				g.trees[y * g.cols + x] = 1
	sim.ground = g
	sim.arrows.clear()
	# a rank of men, side on, their backs to the shots (no shields): count every hit
	var rank: Array[RTSoldier] = []
	for j in 15:
		var t := RTSoldier.new()
		t.side = 1
		t.pos = Vector2(420, 544 + j * 0.8)
		t.hp = 1.0e9
		t.facing = Vector2.RIGHT
		rank.append(t)
	sim.soldiers = rank
	var hits := 0
	for i in 400:
		var a := RTSoldier.new()
		a.side = 0
		a.shot = 180.0
		a.ammo = 1
		a.atk = 5.0
		a.pos = Vector2(250, 550)
		a.group = "missile"
		sim._shoot(a, rank[7])
		var before := 0.0
		for t in rank:
			before += t.hp
		for k in 120:
			sim._rehash()
			sim._arrows_step(1.0 / 30.0)
		var after := 0.0
		for t in rank:
			after += t.hp
		if after < before:
			hits += 1
	return hits


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

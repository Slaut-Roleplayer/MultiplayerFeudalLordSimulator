extends SceneTree
## Runs the economy for a few months, headless, and reports.
##   godot --headless --script res://tests/test_economy.gd [-- --days=120]

var failures := 0


func _init() -> void:
	var days := 120
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--days="):
			days = int(a.substr(7))
	var t0 := Time.get_ticks_msec()
	var sim := WorldSim.new()
	sim.setup(WorldData.load_default())
	print("setup: %d ms, %d markets, %d caravans, %d dealer links" % [Time.get_ticks_msec() - t0, sim.markets.size(), sim.caravans().size(), sim.peddler_pair_count()])
	var db := sim.db
	var cal := PackedStringArray()
	for k in sim.calibration:
		var v: float = sim.calibration[k]
		if v < 0.5 or v > 2.0:
			cal.append("%s x%.2f" % [k, v])
	print("calibration, big corrections: ", ", ".join(cal))
	var spread0 := _spread(sim)

	var slowest := 0.0
	var total_ms := 0.0
	t0 = Time.get_ticks_msec()
	for d in days:
		var t1 := Time.get_ticks_usec()
		sim.advance(24.0)
		var ms := (Time.get_ticks_usec() - t1) / 1000.0
		total_ms += ms
		slowest = maxf(slowest, ms)
		if d in [0, 9, 29, 59, days - 1]:
			print("day %3d: price spread %.3f  food %.2f  caravan silver %d  traded %d" % [d + 1, _spread(sim), _food(sim), int(_silver(sim)), int(_sum(sim.traded))])
	print("simulated %d days in %d ms (avg %.1f ms/day, slowest %.1f ms, daily tick %.1f ms)" % [days, Time.get_ticks_msec() - t0, total_ms / days, slowest, sim.daily_ms])
	print("decisions %d, average candidates looked at %.1f of %d markets" % [sim.decisions, float(sim.candidates_seen) / maxi(1, sim.decisions), sim.markets.size()])

	# caravans
	var profits := []
	var sent := 0.0
	var trips := 0
	for c in sim.caravans():
		profits.append(c.profit)
		sent += c.sent_home
		trips += c.trips
	profits.sort()
	print("caravans: trading profit median %d, worst %d, best %d; sent home %d in total; %d trips; %d bailouts" % [int(profits[profits.size() / 2]), int(profits[0]), int(profits[profits.size() - 1]), int(sent), trips, sim.bailouts])
	for naval in [false, true]:
		var p2 := []
		var t2 := 0
		var modes := [0.0, 0.0, 0.0]
		for c in sim.caravans():
			if c.naval == naval:
				p2.append(c.profit)
				t2 += c.trips
		p2.sort()
		if not p2.is_empty():
			print("  %s: %d, median profit %d, %d trips" % ["ships" if naval else "wagons", p2.size(), int(p2[p2.size() / 2]), t2])
	print("trip time vs estimate: wagons x%.2f, ships x%.2f" % [sim.trip_ratio[0] / maxf(1.0, sim.trip_ratio[1]), sim.trip_ratio_naval[0] / maxf(1.0, sim.trip_ratio_naval[1])])
	print("roads: %d km, %d bridges, %d built during the run" % [int(sim.world.roads.length_px / sim.world.cell_px * 8.0), sim.world.roads.bridges.size(), sim.roads_built])
	check(float(profits[profits.size() / 2]) > 0.0, "the median caravan should make money")

	# what moved
	var moved := []
	for g in db.count():
		moved.append([sim.traded[g] * db.base_price[g], g])
	moved.sort_custom(func(a, b): return a[0] > b[0])
	var line := PackedStringArray()
	for i in 12:
		line.append("%s %d" % [db.good_name(moved[i][1]), int(sim.traded[moved[i][1]])])
	print("most traded (by value): ", ", ".join(line))

	# workshops
	var made := db.zeros()
	for m in sim.markets:
		for g in db.count():
			made[g] += m.made_today[g]
	line = PackedStringArray()
	for g in db.count():
		if made[g] > 0.5:
			line.append("%s %.0f" % [db.good_name(g), made[g]])
	print("workshop output on the last day: ", ", ".join(line))

	# food by people
	var fby := {}
	var cnt := {}
	for m in sim.markets:
		fby[m.culture] = fby.get(m.culture, 0.0) + m.food_filled
		cnt[m.culture] = cnt.get(m.culture, 0) + 1
	line = PackedStringArray()
	for f in fby:
		line.append("%s %.2f" % [f, fby[f] / cnt[f]])
	print("food needs met: ", ", ".join(line))

	# sanity
	for m in sim.markets:
		check(is_finite(m.gold), "%s gold is not a number" % m.settlement["name"])
		for g in db.count():
			check(m.stock[g] >= -0.001, "%s has negative %s" % [m.settlement["name"], db.good_name(g)])
			var k := m.price(g) / db.base_price[g]
			check(k >= 0.499 and k <= 2.001, "%s price of %s out of range: x%.2f" % [m.settlement["name"], db.good_name(g), k])
	for c in sim.caravans():
		check(is_finite(c.gold), "%s gold is not a number" % c.name)
		check(c.cargo_weight(db) <= c.capacity + 1.0, "%s is overloaded" % c.name)
	print("price spread day 1 -> day %d: %.3f -> %.3f" % [days, spread0, _spread(sim)])
	# Prices outside the natural band (-33.3% .. +66.6%) should be rare.
	var band := _band(sim)
	print("prices by factor: below x0.67 %.1f%%, x0.67-0.9 %.1f%%, x0.9-1.1 %.1f%%, x1.1-1.67 %.1f%%, above x1.67 %.1f%%" % band)
	check(band[0] + band[4] < 5.0, "too many prices outside the natural band: %.1f%%" % (band[0] + band[4]))
	# Everyday goods: share of the places that use them with at least a third of what they want.
	line = PackedStringArray()
	for id in ["grain", "livestock", "salt", "timber", "pottery", "cloth", "leather", "tools", "iron", "wool", "weapons"]:
		var g := db.gi(id)
		var users := 0
		var ok := 0
		for m in sim.markets:
			if m.desired[g] > 0.01:
				users += 1
				if m.stock[g] >= m.desired[g] * 0.66:
					ok += 1
		line.append("%s %d%%" % [id, int(100.0 * ok / maxi(1, users))])
	print("supplied (two thirds of a full stock or more): ", ", ".join(line))
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


## Average distance of price factors from 1.0 over goods people actually use.
func _spread(sim: WorldSim) -> float:
	var t := 0.0
	var n := 0
	for m in sim.markets:
		for g in sim.db.count():
			if m.ref[g] > 0.01 and sim.db.goods[g]["cat"] != "labour": # slaves: supplied only by players
				t += absf(m.price(g) / sim.db.base_price[g] - 1.0)
				n += 1
	return t / maxi(1, n)


## Shares of prices by factor, over goods each market makes or uses.
func _band(sim: WorldSim) -> Array:
	var b := [0.0, 0.0, 0.0, 0.0, 0.0]
	var n := 0
	for m in sim.markets:
		for g in sim.db.count():
			if sim.db.goods[g]["cat"] == "labour":
				continue # slaves: nobody produces them, only players sell them
			if m.ref[g] <= 0.01:
				continue
			var k := m.price(g) / sim.db.base_price[g]
			n += 1
			if k < 0.666:
				b[0] += 1
			elif k < 0.9:
				b[1] += 1
			elif k <= 1.1:
				b[2] += 1
			elif k <= 1.668:
				b[3] += 1
			else:
				b[4] += 1
	for i in 5:
		b[i] = 100.0 * b[i] / maxi(1, n)
	return b


func _food(sim: WorldSim) -> float:
	var t := 0.0
	for m in sim.markets:
		t += m.food_filled
	return t / sim.markets.size()


func _silver(sim: WorldSim) -> float:
	var t := 0.0
	for c in sim.caravans():
		t += c.gold
	return t


func _sum(a: PackedFloat32Array) -> float:
	var t := 0.0
	for x in a:
		t += x
	return t


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		if failures <= 15:
			printerr("FAIL: " + what)

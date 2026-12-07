extends SceneTree
## Headless checks for the campaign data:
##   godot --headless --script res://tests/test_campaign.gd

var failures := 0


func _init() -> void:
	var t0 := Time.get_ticks_msec()
	var w := WorldData.load_default()
	print("loaded in %d ms: %d settlements, %d factions, %d clans" % [Time.get_ticks_msec() - t0, w.settlements.size(), w.factions.size(), w.clans.size()])

	var roles := {}
	for s in w.settlements:
		roles[s["role"]] = roles.get(s["role"], 0) + 1
		check(w.is_land(s["pos"]), "%s (%d) is in the water" % [s["name"], s["id"]])
		check(w.factions.has(s["faction"]), "%s has an unknown faction" % s["name"])
		if s["role"] == "village":
			var c: Dictionary = w.by_id.get(s["bound_to"], {})
			check(not c.is_empty() and s["id"] in c["villages"], "village %s is not bound both ways" % s["name"])
		elif s["role"] == "town":
			check(s["villages"].size() >= 3 and s["villages"].size() <= 5, "town %s has %d villages" % [s["name"], s["villages"].size()])
		else:
			check(s["villages"].size() >= 1 and s["villages"].size() <= 3, "castle %s has %d villages" % [s["name"], s["villages"].size()])
	print("roles: ", roles)

	# Every faction capital can reach most other capitals over land (islands aside).
	var caps := []
	for f in w.factions:
		var c := w.capital_of(f)
		if not c.is_empty():
			caps.append(c)
	var reached := 0
	var tried := 0
	t0 = Time.get_ticks_msec()
	for a in caps:
		for b in caps:
			if a != b:
				tried += 1
				var p := w.find_path(a["pos"], b["pos"])
				if not p.is_empty() and p[p.size() - 1].distance_to(b["pos"]) < 1.0:
					reached += 1
	print("capital-to-capital paths: %d of %d reachable (%d ms)" % [reached, tried, Time.get_ticks_msec() - t0])
	check(reached >= tried * 0.7, "too many capitals cut off from each other")

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		if failures <= 20:
			printerr("FAIL: " + what)

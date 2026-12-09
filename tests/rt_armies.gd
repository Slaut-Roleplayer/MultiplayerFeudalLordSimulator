extends RefCounted
## The armies commanders fight with in tests/rt_tournament.gd and tests/rt_trace.gd: the same
## size, random make-up and a random spot on the map from a seed (so a swap or a trace gets the same two); with `same`
## both alike, so only the commanders differ.

const TEMPLATES := ["levy", "militia", "warband", "garrison", "caravan_guard", "peasants"]


static func make(units: UnitDB, w: WorldData, seed: int, same: bool) -> RTSim:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var cultures := units.cultures()
	var groups := []
	var size := rng.randi_range(300, 1500)
	var plan := []
	for s in 2:
		var culture: String = cultures[rng.randi() % cultures.size()]
		var parts := []
		for p in rng.randi_range(1, 3):
			parts.append(TEMPLATES[rng.randi() % TEMPLATES.size()])
		plan.append({"culture": culture, "parts": parts, "morale": rng.randf_range(35.0, 70.0), "seed": rng.randi()})
	if same:
		plan[1] = plan[0]
	for s in 2:
		var g := Group.new()
		g.name = "Army %d" % s
		g.morale = plan[s]["morale"]
		var r2 := RandomNumberGenerator.new()
		r2.seed = plan[s]["seed"]
		for p in plan[s]["parts"]:
			units.raise_into(g, r2, plan[s]["culture"], p, size / plan[s]["parts"].size())
		groups.append(g)
	var sim := RTSim.new()
	# a random spot on land, so the ground (woods, marsh, hills, open) differs by seed
	var at := Vector2(1000, 1000)
	for i in 200:
		var p := Vector2(rng.randf() * w.map_size.x, rng.randf() * w.map_size.y)
		if w.is_land(p):
			at = p
			break
	groups[0].pos = at
	groups[1].pos = at
	sim.setup(groups[0], groups[1], units, w, rng, null)
	return sim

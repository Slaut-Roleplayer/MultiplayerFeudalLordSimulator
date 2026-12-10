extends RefCounted
## The armies commanders fight with in tests/rt_tournament.gd and tests/rt_trace.gd: the same
## size, random make-up and a random spot on the map from a seed (so a swap or a trace gets the same two); with `same`
## both alike, so only the commanders differ.

const TEMPLATES := ["levy", "militia", "warband", "garrison", "caravan_guard", "peasants"]


## The riders' army ("horde"): 55% horse archers, 25% other riders, the rest (20%) raised
## from a random template. Only for these tests.
const HORDE := {"rank": "seasoned", "mix": {"archer/noshield/light/mounted": 55, "fighter/shield/light/mounted": 15, "spearman/shield/heavy/mounted": 10}}


## The archers' army ("archers"): 40% archers on foot, the rest spearmen, swordsmen and a
## few riders. Only for these tests.
const ARCHERS := {"rank": "seasoned", "mix": {"archer/noshield/light/foot": 40, "spearman/shield/medium/foot": 30, "fighter/shield/medium/foot": 18, "fighter/shield/light/mounted": 12}}


## `kinds`: per army, "random" (1-3 random templates), "horde" or "archers". `flip`: the second army on
## side 0 (the same two armies, sides swapped).
## The kinds of field the tests go through, one per seed in turn ("+": hilly, "~": a river).
const FIELDS := ["plain", "forest+", "dunes", "scrub~", "marsh", "plain+~", "forest", "snow+"]


## `field`: a kind of ground ("+" for hilly); "" for the ground of a random spot on the map.
static func make(units: UnitDB, w: WorldData, seed: int, same: bool, kinds := ["random", "random"], flip := false, field := "") -> RTSim:
	units.rules["templates"]["_horde"] = HORDE
	units.rules["templates"]["_archers"] = ARCHERS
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
		if kinds[s] == "archers":
			# a people that fights on foot (steppe peoples put their archers on horses)
			units.raise_into(g, r2, "torc", "_archers", size)
		elif kinds[s] == "horde":
			units.raise_into(g, r2, plan[s]["culture"], "_horde", int(size * 0.8))
			units.raise_into(g, r2, plan[s]["culture"], plan[s]["parts"][0], size - int(size * 0.8))
		else:
			for p in plan[s]["parts"]:
				units.raise_into(g, r2, plan[s]["culture"], p, size / plan[s]["parts"].size())
		groups.append(g)
	if flip:
		groups.reverse()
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
	if field != "":
		sim.field_kind = field.replace("+", "").replace("~", "")
		sim.field_rough = field.contains("+")
		sim.field_river = 2 if field.contains("~") else 0
		sim.field_seed = seed
	sim.setup(groups[0], groups[1], units, w, rng, null)
	return sim

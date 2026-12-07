extends SceneTree
## Grows the starting road network: runs the world headless for a few seasons with no roads
## (or the current ones), lets the traffic of caravans, villagers and dealers decide where
## roads go, and saves them to data/campaign/roads.json, which the game loads at start.
##   godot --headless --script res://tools/roads/build_roads.gd -- [--days=180] [--keep]
## --keep starts from the existing roads instead of none.


func _init() -> void:
	var days := 180
	var keep := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--days="):
			days = int(a.substr(7))
		elif a == "--keep":
			keep = true
	var world := WorldData.load_default()
	if not keep:
		world.roads = RoadNetwork.new()
		world.roads.setup(world.nav_size.x, world.cell_px)
	var sim := WorldSim.new()
	sim.setup(world)
	var t0 := Time.get_ticks_msec()
	var last := 0
	for d in days:
		sim.advance(24.0)
		if sim.roads_built != last:
			print("day %3d: %d roads, %d road cells, %d km of road, %d bridges" % [sim.day, sim.roads_built, world.roads.node_count(), int(world.roads.length_px / world.cell_px * 8.0), world.roads.bridges.size()])
			last = sim.roads_built
	var err := sim.save_roads(WorldData.ROADS_PATH)
	print("simulated %d days in %d s; saved %s: %s" % [days, (Time.get_ticks_msec() - t0) / 1000, WorldData.ROADS_PATH, error_string(err)])
	var c := sim.crossings.keys()
	c.sort_custom(func(x, y): return sim.crossings[x] > sim.crossings[y])
	var line := PackedStringArray()
	for i in mini(8, c.size()):
		var cell: int = c[i]
		line.append("(%d,%d) %dh%s" % [cell % world.nav_size.x, cell / world.nav_size.x, int(sim.crossings[cell]), " bridged" if world.roads.bridges.has(cell) else ""])
	print("most forded river spots: ", ", ".join(line))
	quit()

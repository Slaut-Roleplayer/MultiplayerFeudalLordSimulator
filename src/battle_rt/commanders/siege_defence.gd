class_name SiegeDefence
extends RTCommander
## The defenders of a besieged settlement (RTSim.siege). Archers up on the outer ring's walk
## (or just behind it, where it has none) along the stretch facing the attackers, shooting;
## infantry formed up behind the gate nearest the attackers; riders kept in the middle. Once
## the enemy is in (through a gate, a gap, or up a ladder onto the walk), the infantry and the
## riders go at him, and the archers too when he is upon them.


func _init() -> void:
	version = 0


func deploy(sim: RTSim, side: int) -> void:
	decide(sim, side)
	sim._slot_tick = 0.0
	sim._slots()
	for m in sim.soldiers:
		if m.side == side and m.active():
			m.pos = m.slot
			m.free = m.slot
			m.up = sim.siege.up_at(m.pos)


func decide(sim: RTSim, side: int) -> void:
	var s := sim.siege
	if s == null:
		return
	var foe := 1 - side
	var them := sim._enemy_centre(side)
	# is the enemy in? any of his men inside the outer ring, or up on its walk
	var inside := false
	for e in sim._alive[foe]:
		if s.depth(e.pos) >= 1 or e.up > 0.5:
			inside = true
			break
		for g in s.gates:
			if g["open"] and e.pos.distance_to(g["pos"]) < 10.0:
				inside = true # in the gateway
	
	var wall_ring := 0
	# archers on the walls, facing the enemy
	var arch: Dictionary = sim.group_info(side, "missile")
	if int(arch["men"]) > 0:
		_fire(sim, side, "missile", true)
		var places := s.wall_places(wall_ring, int(arch["men"]), them, 1.6)
		sim.orders[side]["missile"]["places"] = places
		_order(sim, side, "missile", "hold")
	# infantry behind the gate nearest the enemy; at him once he is in
	var inf: Dictionary = sim.group_info(side, "infantry")
	if int(inf["men"]) > 0:
		if inside:
			sim.orders[side]["infantry"].erase("places")
			_form(sim, side, "infantry", "line")
			_order(sim, side, "infantry", "charge")
		else:
			var g := _gate_near(s, them)
			if g.is_empty():
				# no gate: along the wall, behind the archers
				sim.orders[side]["infantry"]["places"] = s.wall_places(wall_ring, int(inf["men"]), them, 1.2)
				_order(sim, side, "infantry", "hold")
			else:
				var n: Vector2 = g["n"]
				var at: Vector2 = (g["in"] as Vector2) - n * 6.0
				sim.orders[side]["infantry"].erase("places")
				_form(sim, side, "infantry", "line")
				sim.order(side, ["infantry"], "move", at)
				sim.orders[side]["infantry"]["facing"] = n
	# riders in the middle, then at whoever is in
	for gr in ["cavalry", "missile_cavalry"]:
		if int(sim.group_info(side, gr)["men"]) == 0:
			continue
		if inside:
			_order(sim, side, gr, "charge")
		else:
			sim.order(side, [gr], "move", s.centre)


func _gate_near(s: SiegeField, p: Vector2) -> Dictionary:
	var best := {}
	var bd := INF
	for g in s.gates:
		if int(g["ring"]) != 0:
			continue
		var d := (g["pos"] as Vector2).distance_to(p)
		if d < bd:
			bd = d
			best = g
	return best

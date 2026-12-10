class_name CommanderV3
extends RTCommander
## Version 3: version 2, and he reads the field as it changes.
## - Infantry: a shield wall while arrows fall on it and no one is at hand, a square when
##   enemy riders come close and his own riders can't meet them, a line to fight.
## - Archers fall back behind the infantry when enemy footmen get close; out of arrows, they
##   draw swords.
## - Riders form a wedge and go for the enemy's archers, then for whichever enemy group is
##   already locked with his infantry (a blow in the back), else for the nearest.
## - When the enemy wavers (morale under 40) or he is clearly the stronger, everyone charges.


func _init() -> void:
	version = 3


func decide(sim: RTSim, side: int) -> void:
	var foe := 1 - side
	var mine := _ranged_power(sim, side)
	var theirs := _ranged_power(sim, foe)
	var inf: Dictionary = sim.group_info(side, "infantry")
	var cav: Dictionary = sim.group_info(side, "cavalry")
	var arch: Dictionary = sim.group_info(side, "missile")
	var near_inf: Array = sim.nearest_enemy_to(side, inf["centre"])
	var close: float = near_inf[1]
	var enemy_cav: Dictionary = sim.group_info(foe, "cavalry")
	var all_in: bool = sim.morale[foe] < 40.0 or sim.side_power(side) > sim.side_power(foe) * 1.6

	# horse archers: always harass
	_fire(sim, side, "missile_cavalry", true)
	_skirmish(sim, side, "missile_cavalry", not all_in)
	_order(sim, side, "missile_cavalry", "charge")

	# archers
	_fire(sim, side, "missile", true)
	var near_arch: Array = sim.nearest_enemy_to(side, arch["centre"])
	if float(arch["ammo"]) <= 0.05:
		_order(sim, side, "missile", "charge")
	elif near_arch[0] != null and not (near_arch[0] as RTSoldier).mounted and float(near_arch[1]) < sim.u(120.0) and int(inf["men"]) > 0:
		var back: Vector2 = inf["centre"] - _forward(sim, side) * sim.u(70.0)
		_order(sim, side, "missile", "move", back)
	elif mine <= theirs * 1.2 or all_in:
		_order(sim, side, "missile", "charge") # get in range
	else:
		_order(sim, side, "missile", "hold")

	# infantry
	var riders_close := false
	for e in sim._near(inf["centre"], sim.u(200.0)):
		if e.side == foe and e.mounted and e.active() and e.pos.distance_to(inf["centre"]) < sim.u(200.0):
			riders_close = true
			break
	if riders_close and float(cav["power"]) < float(enemy_cav["power"]) * 0.8 and close > 40.0:
		_form(sim, side, "infantry", "square")
		_order(sim, side, "infantry", "hold")
	elif sim.under_fire[side] > 3.0 and close > sim.u(150.0) and mine <= theirs:
		_form(sim, side, "infantry", "shieldwall")
		if near_inf[0] != null:
			_order(sim, side, "infantry", "move", (near_inf[0] as RTSoldier).pos)
	elif all_in or close < sim.u(180.0) or mine <= theirs * 1.2:
		_form(sim, side, "infantry", "line")
		if close < sim.u(180.0) or all_in:
			_order(sim, side, "infantry", "charge")
		elif near_inf[0] != null:
			_order(sim, side, "infantry", "move", (near_inf[0] as RTSoldier).pos)
	else:
		_form(sim, side, "infantry", "shieldwall")
		_order(sim, side, "infantry", "hold")

	# riders
	_form(sim, side, "cavalry", "wedge")
	if int(sim.group_info(foe, "missile")["men"]) > 0 and float(sim.group_info(foe, "missile")["ammo"]) > 0.05:
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("missile"), 0))
	elif close < sim.u(60.0) and near_inf[0] != null:
		# their men locked with my infantry: hit them from behind
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find((near_inf[0] as RTSoldier).group) if (near_inf[0] as RTSoldier).group in RTSim.GROUPS else 0, 0))
	elif all_in or sim.time > 8.0:
		_order(sim, side, "cavalry", "charge")


func _forward(sim: RTSim, side: int) -> Vector2:
	var f: Vector2 = sim.orders[side]["infantry"]["facing"]
	return f if f != Vector2.ZERO else (Vector2.RIGHT if side == 0 else Vector2.LEFT)

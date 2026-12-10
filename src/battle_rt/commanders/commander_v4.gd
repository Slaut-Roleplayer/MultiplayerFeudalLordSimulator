class_name CommanderV4
extends RTCommander
## Version 4: hammer and anvil.
## - Infantry (the anvil) advances in line on the enemy's infantry. If his archers are the
##   better, it halts out of reach and lets them shoot; it closes the rest of the way in a
##   shield wall while arrows fall on it, and charges when close. A square if enemy riders
##   come close and his own can't meet them.
## - Archers keep just behind the infantry and shoot; out of arrows, they stay back.
## - Riders (the hammer) wait on the flank in a wedge. They go for the enemy's archers if
##   those stand unguarded, and once the infantry is locked in, for the enemy group it is
##   fighting, from behind.
## - Horse archers skirmish and shoot.
## - When the enemy wavers or he is clearly the stronger, everyone charges.


func _init() -> void:
	version = 4


func decide(sim: RTSim, side: int) -> void:
	var foe := 1 - side
	var mine := _ranged_power(sim, side)
	var theirs := _ranged_power(sim, foe)
	var inf: Dictionary = sim.group_info(side, "infantry")
	var cav: Dictionary = sim.group_info(side, "cavalry")
	var their_inf: Dictionary = sim.group_info(foe, "infantry")
	var their_arch: Dictionary = sim.group_info(foe, "missile")
	var near_inf: Array = sim.nearest_enemy_to(side, inf["centre"])
	var close: float = near_inf[1]
	var fwd := _forward(sim, side)
	var all_in: bool = sim.morale[foe] < 40.0 or sim.side_power(side) > sim.side_power(foe) * 1.5

	# horse archers
	_fire(sim, side, "missile_cavalry", true)
	_skirmish(sim, side, "missile_cavalry", not all_in)
	_order(sim, side, "missile_cavalry", "charge")

	# infantry
	var riders_close := false
	for e in sim._near(inf["centre"], sim.u(180.0)):
		if e.side == foe and e.mounted and e.active() and e.pos.distance_to(inf["centre"]) < sim.u(180.0):
			riders_close = true
			break
	var aim: Vector2 = their_inf["centre"] if int(their_inf["men"]) > 0 else (near_inf[0] as RTSoldier).pos if near_inf[0] != null else inf["centre"]
	if all_in or close < sim.u(120.0):
		_form(sim, side, "infantry", "line")
		_order(sim, side, "infantry", "charge")
	elif riders_close and float(cav["power"]) < float(sim.group_info(foe, "cavalry")["power"]) * 0.8:
		_form(sim, side, "infantry", "square")
		_order(sim, side, "infantry", "hold")
	elif mine > theirs * 1.2 and float(sim.group_info(side, "missile")["ammo"]) > 0.15:
		# let the bows work: stand off just out of their reach
		_form(sim, side, "infantry", "shieldwall")
		var dist: float = inf["centre"].distance_to(aim)
		if dist > sim.u(380.0):
			_order(sim, side, "infantry", "move", aim - (aim - inf["centre"]).normalized() * sim.u(320.0))
		else:
			_order(sim, side, "infantry", "hold")
	else:
		_form(sim, side, "infantry", "shieldwall" if sim.under_fire[side] > 2.0 else "line")
		_order(sim, side, "infantry", "move", aim)

	# archers: just behind the infantry
	_fire(sim, side, "missile", true)
	if all_in and float(sim.group_info(side, "missile")["ammo"]) <= 0.05:
		_order(sim, side, "missile", "charge")
	elif int(inf["men"]) > 0:
		_order(sim, side, "missile", "move", inf["centre"] - fwd * sim.u(55.0))
	else:
		_order(sim, side, "missile", "charge")

	# riders
	_form(sim, side, "cavalry", "wedge")
	var guarded: bool = int(their_arch["men"]) == 0 or (int(their_inf["men"]) > 0 and their_arch["centre"].distance_to(their_inf["centre"]) < sim.u(150.0))
	if all_in:
		_order(sim, side, "cavalry", "charge")
	elif close < sim.u(50.0) and near_inf[0] != null and (near_inf[0] as RTSoldier).group in RTSim.GROUPS:
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find((near_inf[0] as RTSoldier).group), 0))
	elif not guarded and float(their_arch["ammo"]) > 0.05:
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("missile"), 0))
	elif int(inf["men"]) > 0:
		var flank := Vector2(-fwd.y, fwd.x) * sim.u(160.0)
		_order(sim, side, "cavalry", "move", inf["centre"] + flank)
	else:
		_order(sim, side, "cavalry", "charge")


func _forward(sim: RTSim, side: int) -> Vector2:
	var f: Vector2 = sim.orders[side]["infantry"]["facing"]
	return f if f != Vector2.ZERO else (Vector2.RIGHT if side == 0 else Vector2.LEFT)

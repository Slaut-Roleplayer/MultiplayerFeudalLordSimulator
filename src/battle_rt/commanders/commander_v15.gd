class_name CommanderV15
extends CommanderV14
## Version 15, the general of a riders' army (most of it horse archers): he wears the enemy
## down with arrows and closes only when he is ready.
## - Horse archers ride to bow range, shoot, and fall back when anyone comes close
##   (skirmish), so men on foot can't catch them; out of arrows, they go in with blades.
## - Riders guard the horse archers: they meet enemy riders coming at them (or at any of his
##   groups); with the enemy's riders beaten or gone, they go for his archers (the only ones
##   who can answer the horse archers), then into his infantry once it wavers, is locked, or
##   the horse archers are out of arrows.
## - The few on foot hold their place: a shield wall (a square against riders), archers
##   behind it shooting; they go in when the enemy is upon them or wavers.
## - When the enemy wavers (morale under 40), or arrows run out, everyone goes in.


func _init() -> void:
	version = 15


func decide(sim: RTSim, side: int) -> void:
	var foe := 1 - side
	var wavering: bool = sim.morale[foe] < 40.0
	var ha: Dictionary = sim.group_info(side, "missile_cavalry")
	var cav: Dictionary = sim.group_info(side, "cavalry")
	var inf: Dictionary = sim.group_info(side, "infantry")
	var their_cav: Dictionary = sim.group_info(foe, "cavalry")
	var their_inf: Dictionary = sim.group_info(foe, "infantry")
	var their_arch: Dictionary = sim.group_info(foe, "missile")
	var dry: bool = int(ha["men"]) == 0 or float(ha["ammo"]) <= 0.05
	var all_in := wavering or dry
	# horse archers
	_fire(sim, side, "missile_cavalry", true)
	_skirmish(sim, side, "missile_cavalry", not all_in)
	_form(sim, side, "missile_cavalry", "loose")
	_order(sim, side, "missile_cavalry", "charge")
	# the few on foot
	var mine: Vector2 = inf["centre"] if int(inf["men"]) > 0 else (ha["centre"] if int(ha["men"]) > 0 else cav["centre"])
	var near: Array = sim.nearest_enemy_to(side, mine)
	var free_riders := int(their_cav["men"]) > 0 and int(their_cav["men"]) - int(their_cav["engaged"]) > int(their_cav["men"]) / 2
	if all_in or float(near[1]) < sim.u(130.0):
		_committed = true
	if free_riders and not wavering and Vector2(their_cav["centre"]).distance_to(inf["centre"]) < sim.u(160.0):
		_form(sim, side, "infantry", "square")
		_order(sim, side, "infantry", "hold")
	elif _committed:
		_form(sim, side, "infantry", "line")
		_order(sim, side, "infantry", "charge")
	else:
		_form(sim, side, "infantry", "shieldwall")
		_order(sim, side, "infantry", "hold")
	_fire(sim, side, "missile", true)
	if all_in:
		_order(sim, side, "missile", "charge")
	# riders
	if int(cav["men"]) == 0:
		return
	_form(sim, side, "cavalry", "wedge")
	if all_in:
		_order(sim, side, "cavalry", "charge")
		return
	var c: Vector2 = cav["centre"]
	if int(their_cav["men"]) > 0 and (float(their_cav["power"]) > float(cav["power"]) * 0.3 or _threatens(sim, side, their_cav["centre"], c, mine, sim.group_info(side, "missile"))):
		if _threatens(sim, side, their_cav["centre"], c, mine, sim.group_info(side, "missile")):
			_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("cavalry"), 0))
		else:
			# keep near the horse archers, between them and the enemy's riders
			var by: Vector2 = ha["centre"] if int(ha["men"]) > 0 else mine
			_order(sim, side, "cavalry", "move", _inside(sim, by.lerp(their_cav["centre"], 0.25)))
		return
	if int(their_arch["men"]) > 0 and float(their_arch["ammo"]) > 0.05:
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("missile"), 0))
		return
	if int(their_inf["men"]) > 0 and (sim.morale[foe] < 55.0 or int(their_inf["engaged"]) >= maxi(3, int(their_inf["men"]) / 4)):
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("infantry"), 0))
		return
	var by2: Vector2 = ha["centre"] if int(ha["men"]) > 0 else mine
	_order(sim, side, "cavalry", "move", _inside(sim, by2))

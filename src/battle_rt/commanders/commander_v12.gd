class_name CommanderV12
extends RTCommander
## Version 12, after blows from the flank and from behind began to count. Traced against
## version 1 (tests/rt_trace.gd), version 10's riders were cut down from behind while riding
## past the enemy's riders towards his archers, and its infantry, charging in a line, was
## ridden down meanwhile. Here, version 9, but:
## - infantry: a square when enemy riders that nobody holds come close (a square has no flank
##   and no rear), back in its shield wall or its charge once they are gone or held;
## - riders: after a few seconds, at the enemy's riders, above all those fighting my
##   infantry (their backs are to mine); with no enemy riders left, into whatever enemy is
##   locked with my infantry, then anyone.

var _committed := false


func _init() -> void:
	version = 12


func decide(sim: RTSim, side: int) -> void:
	var foe := 1 - side
	var inf: Dictionary = sim.group_info(side, "infantry")
	var cav: Dictionary = sim.group_info(side, "cavalry")
	var their_cav: Dictionary = sim.group_info(foe, "cavalry")
	var near: Array = sim.nearest_enemy_to(side, inf["centre"])
	var outshot := _ranged_power(sim, foe) > _ranged_power(sim, side) * 1.2
	var wavering: bool = sim.morale[foe] < 40.0
	if wavering or float(near[1]) < 130.0 or (outshot and sim.time > 4.0) or sim.time > 60.0 or int(inf["men"]) == 0:
		_committed = true
	# riders of his coming at the infantry, not held by mine
	var riders_free := int(their_cav["men"]) - int(their_cav["engaged"])
	var riders_close: bool = int(their_cav["men"]) > 0 and riders_free > int(their_cav["men"]) / 2 \
		and Vector2(their_cav["centre"]).distance_to(inf["centre"]) < sim.u(160.0) and not wavering
	if riders_close:
		_form(sim, side, "infantry", "square")
		_order(sim, side, "infantry", "hold")
	elif _committed:
		_form(sim, side, "infantry", "line")
		_order(sim, side, "infantry", "charge")
	else:
		_form(sim, side, "infantry", "shieldwall")
		_order(sim, side, "infantry", "hold")
	# archers and horse archers: version 9's
	_fire(sim, side, "missile", true)
	var arch: Dictionary = sim.group_info(side, "missile")
	if float(arch["ammo"]) <= 0.05 or wavering or sim.time > 180.0:
		_order(sim, side, "missile", "charge")
	if sim.time < float(sim.r["enemy_charge_after"]):
		return
	_fire(sim, side, "missile_cavalry", true)
	_order(sim, side, "missile_cavalry", "charge")
	if int(cav["men"]) == 0:
		return
	_form(sim, side, "cavalry", "wedge")
	if wavering:
		_order(sim, side, "cavalry", "charge")
	elif int(their_cav["men"]) > 0:
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("cavalry"), 0))
	elif int(inf["engaged"]) > 0 and near[0] != null and (near[0] as RTSoldier).group in RTSim.GROUPS:
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find((near[0] as RTSoldier).group), 0))
	else:
		_order(sim, side, "cavalry", "charge")

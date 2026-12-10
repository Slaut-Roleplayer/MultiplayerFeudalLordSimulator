class_name CommanderV14
extends CommanderV13
## Version 14, the defensive general: he lets the enemy come to him and breaks him on his
## line.
## - Infantry: a shield wall where it stands (a square while free enemy riders are close);
##   it goes in only when the enemy is upon it (within 130), wavers, or outshoots it.
## - Archers: behind the infantry, shooting; out of arrows they stay as a reserve, and go in
##   only when the enemy wavers.
## - Riders: beside the infantry, on its wing; they meet enemy riders coming at any of his
##   groups, and strike enemy infantry locked with his own when it is close (within 300).
## - Horse archers: on the other wing, by the infantry, shooting and keeping their distance.
## - When the enemy wavers, everyone goes in.
## If nobody has come near him in 150 s (two defenders facing each other), he attacks as
## version 13 does, so no battle is left hanging.

var _quiet := 0.0 # seconds with no enemy near the infantry
var _attacking := false # tired of waiting: version 13 from here on


func _init() -> void:
	version = 14


func decide(sim: RTSim, side: int) -> void:
	var foe := 1 - side
	var inf: Dictionary = sim.group_info(side, "infantry")
	var near: Array = sim.nearest_enemy_to(side, inf["centre"] if int(inf["men"]) > 0 else sim._enemy_centre(foe))
	if float(near[1]) > sim.u(300.0):
		_quiet += 0.5
	else:
		_quiet = 0.0
	if _quiet >= 150.0:
		_attacking = true
	if _attacking:
		super.decide(sim, side)
		return
	var wavering: bool = sim.morale[foe] < 40.0
	var outshot := _ranged_power(sim, foe) > _ranged_power(sim, side) * 1.2
	var their_cav: Dictionary = sim.group_info(foe, "cavalry")
	var free_riders := int(their_cav["men"]) > 0 and int(their_cav["men"]) - int(their_cav["engaged"]) > int(their_cav["men"]) / 2
	# infantry
	if wavering or float(near[1]) < 130.0 or (outshot and sim.time > 4.0) or int(inf["men"]) == 0:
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
	var mine: Vector2 = inf["centre"]
	var theirs: Vector2 = sim._enemy_centre(side)
	var fwd := (theirs - mine).normalized() if theirs != mine else (Vector2.RIGHT if side == 0 else Vector2.LEFT)
	var wing := Vector2(-fwd.y, fwd.x)
	# archers
	_fire(sim, side, "missile", true)
	if wavering:
		_order(sim, side, "missile", "charge")
	elif int(inf["men"]) > 0:
		_order(sim, side, "missile", "move", _inside(sim, mine - fwd * sim.u(60.0)))
	# horse archers: on the far wing, by the infantry
	_fire(sim, side, "missile_cavalry", true)
	_skirmish(sim, side, "missile_cavalry", not wavering)
	if wavering:
		_order(sim, side, "missile_cavalry", "charge")
	else:
		_order(sim, side, "missile_cavalry", "move", _inside(sim, mine - wing * sim.u(260.0)))
	# riders
	_guard(sim, side, wavering, mine, fwd, wing)


func _guard(sim: RTSim, side: int, wavering: bool, mine: Vector2, fwd: Vector2, wing: Vector2) -> void:
	var foe := 1 - side
	var cav: Dictionary = sim.group_info(side, "cavalry")
	if int(cav["men"]) == 0:
		return
	_form(sim, side, "cavalry", "wedge")
	if wavering:
		_order(sim, side, "cavalry", "charge")
		return
	var c: Vector2 = cav["centre"]
	var their_cav: Dictionary = sim.group_info(foe, "cavalry")
	var their_inf: Dictionary = sim.group_info(foe, "infantry")
	if int(their_cav["men"]) > 0 and _threatens(sim, side, their_cav["centre"], c, mine, sim.group_info(side, "missile")):
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("cavalry"), 0))
		return
	if int(their_inf["men"]) > 0 and int(their_inf["engaged"]) >= maxi(3, int(their_inf["men"]) / 4) \
			and Vector2(their_inf["centre"]).distance_to(c) < sim.u(300.0):
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("infantry"), 0))
		return
	_order(sim, side, "cavalry", "move", _inside(sim, mine + wing * sim.u(240.0) - fwd * sim.u(40.0)))

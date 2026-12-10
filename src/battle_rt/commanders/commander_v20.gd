class_name CommanderV20
extends CommanderV13
## Version 20, the aggressive general (after battles moved to a 3 x 2 km field in metres,
## where version 1's riders galloped ahead of their own infantry and were destroyed alone by
## a defender's whole army). He attacks as one army:
## - infantry advances (a charge closes in formation and runs in only when near), in a
##   shield wall while arrows fall on it;
## - archers keep just behind the infantry and shoot as they come; out of arrows, they go in;
## - riders ride level with the infantry on the side of the enemy's riders, meet those when
##   they come, and take the enemy infantry in the flank once the lines are locked;
## - horse archers shoot from afar, unshielded men first;
## - when the enemy wavers, everyone goes in.
## He deploys on the high ground near his place, like version 18.


func _init() -> void:
	version = 20
	reads_ground = true


func deploy(sim: RTSim, side: int) -> void:
	var spot := _own_high_ground(sim, side, "infantry", sim.u(320.0))
	sim.deploy(side, ["infantry"], spot)
	sim.deploy(side, ["missile"], spot - _ahead(side) * 25.0)
	sim.deploy(side, ["cavalry"], sim.ground.open_near(spot + Vector2(0.0, -70.0) - _ahead(side) * 10.0))
	sim.deploy(side, ["missile_cavalry"], sim.ground.open_near(spot + Vector2(0.0, 70.0) - _ahead(side) * 10.0))


func decide(sim: RTSim, side: int) -> void:
	var foe := 1 - side
	var wavering: bool = sim.morale[foe] < 40.0
	var inf: Dictionary = sim.group_info(side, "infantry")
	var arch: Dictionary = sim.group_info(side, "missile")
	var cav: Dictionary = sim.group_info(side, "cavalry")
	var their_inf: Dictionary = sim.group_info(foe, "infantry")
	var their_cav: Dictionary = sim.group_info(foe, "cavalry")
	var has_inf := int(inf["men"]) > 0
	var mine: Vector2 = inf["centre"] if has_inf else (cav["centre"] if int(cav["men"]) > 0 else sim._home(side, "infantry"))
	var theirs: Vector2 = their_inf["centre"] if int(their_inf["men"]) > 0 else sim._enemy_centre(side)
	var fwd := (theirs - mine).normalized() if theirs != mine else _ahead(side)
	var near: Array = sim.nearest_enemy_to(side, mine)
	var close := float(near[1])
	# infantry: forward, as a body
	if has_inf:
		var arrows_on_us: bool = sim.under_fire[side] > 2.0 and close > 60.0
		_form(sim, side, "infantry", "shieldwall" if arrows_on_us else "line")
		_order(sim, side, "infantry", "charge")
	# archers: right behind the line, shooting; in with blades when out of arrows or the enemy wavers
	_fire(sim, side, "missile", true)
	if int(arch["men"]) > 0:
		if wavering or float(arch["ammo"]) <= 0.05 or not has_inf:
			_order(sim, side, "missile", "charge")
		elif int(inf["engaged"]) > int(inf["men"]) / 4:
			_order(sim, side, "missile", "hold")
		else:
			_order(sim, side, "missile", "move", _inside(sim, mine - fwd * 25.0))
	# horse archers: from afar, unshielded men first
	_fire(sim, side, "missile_cavalry", true)
	_skirmish(sim, side, "missile_cavalry", not wavering)
	_form(sim, side, "missile_cavalry", "loose")
	_order(sim, side, "missile_cavalry", "engage", Vector2(RTSim.GROUPS.find(_soft(sim, foe)), 0))
	# riders: level with the infantry, on the enemy riders' side
	if int(cav["men"]) == 0:
		return
	_form(sim, side, "cavalry", "wedge")
	if wavering or not has_inf:
		_order(sim, side, "cavalry", "charge")
		return
	var c: Vector2 = cav["centre"]
	if int(their_cav["men"]) > 0 and _threatens(sim, side, their_cav["centre"], c, mine, arch):
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("cavalry"), 0))
		return
	if int(their_inf["men"]) > 0 and int(inf["engaged"]) > int(inf["men"]) / 4:
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("infantry"), 0))
		return
	var wing := Vector2(-fwd.y, fwd.x)
	if int(their_cav["men"]) > 0 and wing.dot(Vector2(their_cav["centre"]) - mine) < 0.0:
		wing = -wing
	_order(sim, side, "cavalry", "move", _inside(sim, mine + wing * 70.0 + fwd * 5.0))


## The enemy group arrows hurt most: men without shields first.
func _soft(sim: RTSim, foe: int) -> String:
	for gr in ["missile_cavalry", "missile", "infantry", "cavalry"]:
		if int(sim.group_info(foe, gr)["men"]) > 0:
			return gr
	return "infantry"

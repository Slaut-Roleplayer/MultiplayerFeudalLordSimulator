class_name CommanderV16
extends CommanderV14
## Version 16, the riders' army general again. Traced against version 1 with riders' armies
## on both sides (tests/rt_trace.gd --kind=horde), version 15 rode its horse archers across
## the whole field at once, into the enemy's horse archers standing ready, and they shot the
## nearest enemy: his riders, whose shields stop most arrows from the front. (Skirmishers
## also kept away only from the man they shot at: they now keep away from the nearest enemy.)
## Here:
## - horse archers wait on their side of the field, shooting at whoever comes; they aim at
##   men without shields first (horse archers, then archers, then infantry, riders last) and
##   keep their distance; if nobody comes in 40 s they ride to bow range of his nearest group;
## - riders stay beside the horse archers, between them and the enemy's riders, and meet
##   those when they come close; with the enemy's riders beaten or gone, they go for his
##   archers, then into his infantry once it wavers or is locked;
## - the few on foot hold their place (version 15);
## - when the enemy wavers, or the horse archers are out of arrows, everyone goes in.

var _waited := 0.0


func _init() -> void:
	version = 16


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
	var home_x: float = sim._home(side, "missile_cavalry").x
	var ha_at: Vector2 = ha["centre"] if int(ha["men"]) > 0 else Vector2(home_x, sim.field.y * 0.5)
	var near_ha: Array = sim.nearest_enemy_to(side, ha_at)
	if float(near_ha[1]) > sim.u(400.0):
		_waited += 0.5
	# horse archers
	_fire(sim, side, "missile_cavalry", true)
	_skirmish(sim, side, "missile_cavalry", not all_in)
	_form(sim, side, "missile_cavalry", "loose")
	if all_in:
		_order(sim, side, "missile_cavalry", "charge")
	elif float(near_ha[1]) < 420.0 or _waited >= 40.0:
		_order(sim, side, "missile_cavalry", "engage", Vector2(RTSim.GROUPS.find(_soft_target(sim, foe)), 0))
	else:
		_order(sim, side, "missile_cavalry", "move", Vector2(home_x, sim.field.y * 0.62))
	# the few on foot
	var mine: Vector2 = inf["centre"] if int(inf["men"]) > 0 else ha_at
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
	if int(their_cav["men"]) > 0 and float(their_cav["power"]) > float(cav["power"]) * 0.3:
		if _threatens(sim, side, their_cav["centre"], c, mine, sim.group_info(side, "missile")):
			_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("cavalry"), 0))
		else:
			var toward: Vector2 = (Vector2(their_cav["centre"]) - ha_at).normalized()
			_order(sim, side, "cavalry", "move", _inside(sim, ha_at + toward * sim.u(90.0)))
		return
	if int(their_arch["men"]) > 0 and float(their_arch["ammo"]) > 0.05:
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("missile"), 0))
		return
	if int(their_inf["men"]) > 0 and (sim.morale[foe] < 55.0 or int(their_inf["engaged"]) >= maxi(3, int(their_inf["men"]) / 4)):
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("infantry"), 0))
		return
	_order(sim, side, "cavalry", "move", _inside(sim, ha_at))


## The enemy group arrows hurt most: men without shields first.
func _soft_target(sim: RTSim, foe: int) -> String:
	for gr in ["missile_cavalry", "missile", "infantry", "cavalry"]:
		if int(sim.group_info(foe, gr)["men"]) > 0:
			return gr
	return "infantry"

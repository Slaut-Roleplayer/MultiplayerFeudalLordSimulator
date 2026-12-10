class_name CommanderV2
extends RTCommander
## Version 2: weighs the bows. With the better archers he stands in a shield wall and lets
## them shoot, sending his riders in when the enemy closes; with the worse ones he advances
## in line and charges, his riders going for the enemy archers first. Horse archers skirmish.


func _init() -> void:
	version = 2


func decide(sim: RTSim, side: int) -> void:
	var foe := 1 - side
	var mine := _ranged_power(sim, side)
	var theirs := _ranged_power(sim, foe)
	var inf: Dictionary = sim.group_info(side, "infantry")
	var near: Array = sim.nearest_enemy_to(side, inf["centre"])
	var close: float = near[1]
	for gr in ["missile", "missile_cavalry"]:
		_fire(sim, side, gr, true)
	_skirmish(sim, side, "missile_cavalry", true)
	_order(sim, side, "missile_cavalry", "charge")
	if mine > theirs * 1.2:
		# let the bows work
		_form(sim, side, "infantry", "shieldwall")
		if close < sim.u(160.0):
			_order(sim, side, "infantry", "charge")
		else:
			_order(sim, side, "infantry", "hold")
		if close < sim.u(300.0):
			_order(sim, side, "cavalry", "charge")
	else:
		# close the distance
		_form(sim, side, "infantry", "line")
		if close < sim.u(180.0):
			_order(sim, side, "infantry", "charge")
		elif near[0] != null:
			_order(sim, side, "infantry", "move", (near[0] as RTSoldier).pos)
		_order(sim, side, "missile", "charge")
		if int(sim.group_info(foe, "missile")["men"]) > 0:
			_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("missile"), 0))
		else:
			_order(sim, side, "cavalry", "charge")

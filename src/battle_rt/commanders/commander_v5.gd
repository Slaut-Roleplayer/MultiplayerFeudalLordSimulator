class_name CommanderV5
extends RTCommander
## Version 5: back to what won (version 1 beat version 4 eight times out of eight with the
## same armies: mass and the first clash decide), sharpened.
## - Everyone moves at once; the infantry charges in a line.
## - Archers advance until in range and shoot (fire at will), then go in with blades when
##   their arrows are spent.
## - Riders go for the enemy's archers while those still shoot, otherwise charge.
## - Horse archers skirmish, shooting.


func _init() -> void:
	version = 5


func decide(sim: RTSim, side: int) -> void:
	var foe := 1 - side
	_form(sim, side, "infantry", "line")
	_order(sim, side, "infantry", "charge")
	_fire(sim, side, "missile", true)
	_order(sim, side, "missile", "charge")
	_fire(sim, side, "missile_cavalry", true)
	_skirmish(sim, side, "missile_cavalry", true)
	_order(sim, side, "missile_cavalry", "charge")
	var their_arch: Dictionary = sim.group_info(foe, "missile")
	if int(their_arch["men"]) > 0 and float(their_arch["ammo"]) > 0.05:
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("missile"), 0))
	else:
		_order(sim, side, "cavalry", "charge")

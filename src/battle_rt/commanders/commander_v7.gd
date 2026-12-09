class_name CommanderV7
extends RTCommander
## Version 7: version 1's riders and archers (riders charge after a few seconds, archers
## shoot from where they stand), but the infantry waits in a shield wall for the enemy to
## come, and only charges when he is close, or when he won't come (his own archers outshoot
## mine, or nobody has closed in a minute). Versions 5 and 6 showed that the side that
## arrives strung out loses.


func _init() -> void:
	version = 7


func decide(sim: RTSim, side: int) -> void:
	var foe := 1 - side
	var inf: Dictionary = sim.group_info(side, "infantry")
	var near: Array = sim.nearest_enemy_to(side, inf["centre"])
	var outshot := _ranged_power(sim, foe) > _ranged_power(sim, side) * 1.2
	if float(near[1]) < 130.0 or (outshot and sim.time > 4.0) or sim.time > 60.0:
		_form(sim, side, "infantry", "line")
		_order(sim, side, "infantry", "charge")
	else:
		_form(sim, side, "infantry", "shieldwall")
		_order(sim, side, "infantry", "hold")
	if sim.time >= float(sim.r["enemy_charge_after"]):
		_order(sim, side, "cavalry", "charge")
		_order(sim, side, "missile_cavalry", "charge")

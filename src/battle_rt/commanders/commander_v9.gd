class_name CommanderV9
extends RTCommander
## Version 9: version 8, but the archers keep their place (version 8 lost to version 1
## when its archers walked up to the enemy): they go in with blades only out of arrows,
## when the enemy wavers, or after three minutes.
## - Infantry receives the enemy's charge in a shield wall (version 7);
## - riders: after a few seconds they charge, in a wedge;
## - when the enemy wavers (morale under 40), everyone charges.


func _init() -> void:
	version = 9


func decide(sim: RTSim, side: int) -> void:
	var foe := 1 - side
	var inf: Dictionary = sim.group_info(side, "infantry")
	var near: Array = sim.nearest_enemy_to(side, inf["centre"])
	var outshot := _ranged_power(sim, foe) > _ranged_power(sim, side) * 1.2
	var wavering: bool = sim.morale[foe] < 40.0
	if wavering or float(near[1]) < 130.0 or (outshot and sim.time > 4.0) or sim.time > 60.0 or int(inf["men"]) == 0:
		_form(sim, side, "infantry", "line")
		_order(sim, side, "infantry", "charge")
	else:
		_form(sim, side, "infantry", "shieldwall")
		_order(sim, side, "infantry", "hold")
	_fire(sim, side, "missile", true)
	var arch: Dictionary = sim.group_info(side, "missile")
	if float(arch["ammo"]) <= 0.05 or wavering or sim.time > 180.0:
		_order(sim, side, "missile", "charge")
	if sim.time >= float(sim.r["enemy_charge_after"]):
		_form(sim, side, "cavalry", "wedge")
		_order(sim, side, "cavalry", "charge")
		_fire(sim, side, "missile_cavalry", true)
		_order(sim, side, "missile_cavalry", "charge")

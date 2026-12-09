class_name CommanderV8
extends RTCommander
## Version 8: version 7 (the infantry receives the enemy's charge in a shield wall), and
## no battle left hanging (versions 1 and 7 drew battles after 15 minutes: archers out of
## arrows standing idle on both sides):
## - archers shoot from where they stand; out of arrows, they go in with blades;
## - when the enemy has nobody left who can shoot, my archers walk up and shoot;
## - riders: after a few seconds they charge, in a wedge;
## - when the enemy wavers (morale under 40), everyone charges.


func _init() -> void:
	version = 8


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
	if float(arch["ammo"]) <= 0.05 or wavering or _ranged_power(sim, foe) <= 0.0 or sim.time > 90.0:
		_order(sim, side, "missile", "charge")
	if sim.time >= float(sim.r["enemy_charge_after"]):
		_form(sim, side, "cavalry", "wedge")
		_order(sim, side, "cavalry", "charge")
		_fire(sim, side, "missile_cavalry", true)
		_order(sim, side, "missile_cavalry", "charge")

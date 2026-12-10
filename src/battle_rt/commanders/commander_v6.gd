class_name CommanderV6
extends RTCommander
## Version 6: version 1 (archers shoot from where they stand, the infantry charges after a
## few seconds), but the riders hold back on the flank until the infantry is locked in
## combat, then fall on the enemy group it is fighting. (Version 5, charging everything at
## once, lost every battle to version 1: riders arriving alone are lost.)


func _init() -> void:
	version = 6


func decide(sim: RTSim, side: int) -> void:
	if sim.time < float(sim.r["enemy_charge_after"]):
		return
	_order(sim, side, "infantry", "charge")
	_order(sim, side, "missile_cavalry", "charge")
	var inf: Dictionary = sim.group_info(side, "infantry")
	var near: Array = sim.nearest_enemy_to(side, inf["centre"])
	if int(inf["men"]) == 0 or float(near[1]) < 60.0 or sim.time > 60.0:
		var g := "infantry"
		if near[0] != null and (near[0] as RTSoldier).group in RTSim.GROUPS:
			g = (near[0] as RTSoldier).group
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find(g), 0))
	else:
		var fwd: Vector2 = Vector2.RIGHT if side == 0 else Vector2.LEFT
		_order(sim, side, "cavalry", "move", inf["centre"] + Vector2(0, sim.u(170.0) if inf["centre"].y < sim.field.y * 0.5 else -sim.u(170.0)) - fwd * sim.u(40.0))

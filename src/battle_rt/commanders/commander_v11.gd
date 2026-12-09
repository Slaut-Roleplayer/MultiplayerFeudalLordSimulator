class_name CommanderV11
extends CommanderV10
## Version 11: version 10, whose riders waited on the wing while the enemy's riders ran down
## its horse archers and then fell on its infantry together with his foot
## (tests/rt_trace.gd). The hammer can't wait while the enemy's own hammer is free: here the
## riders first go for the enemy's riders (after a few seconds, like version 9's), and only
## when those are beaten (fewer than a fifth of mine) do they go round into his infantry's
## back or after his archers, as in version 10.


func _init() -> void:
	version = 11


func _riders(sim: RTSim, side: int, wavering: bool) -> void:
	var cav: Dictionary = sim.group_info(side, "cavalry")
	var their_cav: Dictionary = sim.group_info(1 - side, "cavalry")
	if int(cav["men"]) > 0 and not wavering and _hammer != "strike" and _hammer != "raid" \
			and float(their_cav["power"]) > float(cav["power"]) * 0.2:
		_form(sim, side, "cavalry", "wedge")
		if sim.time >= float(sim.r["enemy_charge_after"]):
			_hammer = "meet"
			_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("cavalry"), 0))
		return
	super._riders(sim, side, wavering)

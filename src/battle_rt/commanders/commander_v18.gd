class_name CommanderV18
extends CommanderV13
## Version 18, the cunning general reading the ground: version 13 (hammer and anvil), but
## his infantry waits on the highest open ground near its place (in his own part of the
## field), his archers on the high ground just behind it, and his riders wait in the open.

var _spot := Vector2.INF
var _arch_spot := Vector2.INF


func _init() -> void:
	version = 18
	reads_ground = true


func decide(sim: RTSim, side: int) -> void:
	if _spot == Vector2.INF:
		_spot = _own_high_ground(sim, side, "infantry", sim.u(320.0))
		_arch_spot = sim.ground.high_ground(_spot - _ahead(side) * sim.u(70.0), sim.u(110.0))
	super.decide(sim, side)
	var inf: Dictionary = sim.orders[side]["infantry"]
	if inf["order"] == "hold" and inf["formation"] == "shieldwall" and not _committed:
		_order(sim, side, "infantry", "move", _spot)
	var arch: Dictionary = sim.orders[side]["missile"]
	if arch["order"] == "hold":
		_order(sim, side, "missile", "move", _arch_spot)

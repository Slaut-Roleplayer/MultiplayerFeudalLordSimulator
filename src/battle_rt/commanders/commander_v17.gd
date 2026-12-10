class_name CommanderV17
extends CommanderV14
## Version 17, the defensive general reading the ground (after battlefields got heights,
## woods and marsh): version 14, but he waits on the highest open ground near his place (in
## his own part of the field), his archers on the highest ground just behind his infantry
## (bows carry further from above, and blows land better downhill), and his riders wait in
## the open, not in woods or marsh.

var _spot := Vector2.INF
var _arch_spot := Vector2.INF


func _init() -> void:
	version = 17
	reads_ground = true


func decide(sim: RTSim, side: int) -> void:
	if _spot == Vector2.INF:
		_spot = _own_high_ground(sim, side, "infantry", sim.u(320.0))
		_arch_spot = sim.ground.high_ground(_spot - _ahead(side) * sim.u(70.0), sim.u(110.0))
	super.decide(sim, side)
	_take_ground(sim, side)


## Waiting groups wait on the high ground instead of where they stand.
func _take_ground(sim: RTSim, side: int) -> void:
	var inf: Dictionary = sim.orders[side]["infantry"]
	if inf["order"] == "hold" and inf["formation"] == "shieldwall" and not _committed:
		_order(sim, side, "infantry", "move", _spot)
	var arch: Dictionary = sim.orders[side]["missile"]
	if arch["order"] == "move" or arch["order"] == "hold":
		_order(sim, side, "missile", "move", _arch_spot)


## Deployed at once on the ground he chose (archers behind, riders on the wing in the open).
func deploy(sim: RTSim, side: int) -> void:
	_spot = _own_high_ground(sim, side, "infantry", sim.u(320.0))
	_arch_spot = sim.ground.high_ground(_spot - _ahead(side) * sim.u(70.0), sim.u(110.0))
	sim.deploy(side, ["infantry"], _spot)
	sim.deploy(side, ["missile"], _arch_spot)
	var wing := Vector2(0.0, sim.u(240.0))
	sim.deploy(side, ["cavalry"], sim.ground.open_near(_spot - wing - _ahead(side) * sim.u(40.0)))
	sim.deploy(side, ["missile_cavalry"], sim.ground.open_near(_spot + wing - _ahead(side) * sim.u(40.0)))

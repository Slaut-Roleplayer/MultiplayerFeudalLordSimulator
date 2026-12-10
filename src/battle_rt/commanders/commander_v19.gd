class_name CommanderV19
extends CommanderV16
## Version 19, the riders' general reading the ground: version 16, but his horse archers
## wait on high open ground in his part of the field (bows carry further from above), and
## his riders keep to the open, out of woods and marsh, where they crawl and can't charge.

var _spot := Vector2.INF


func _init() -> void:
	version = 19
	reads_ground = true


func decide(sim: RTSim, side: int) -> void:
	if _spot == Vector2.INF:
		_spot = _own_high_ground(sim, side, "missile_cavalry", sim.u(380.0))
	super.decide(sim, side)
	var ha: Dictionary = sim.orders[side]["missile_cavalry"]
	if ha["order"] == "move":
		_order(sim, side, "missile_cavalry", "move", _spot)


## Horse archers deployed at once on their high ground, the rest by them.
func deploy(sim: RTSim, side: int) -> void:
	_spot = _own_high_ground(sim, side, "missile_cavalry", sim.u(380.0))
	sim.deploy(side, ["missile_cavalry"], _spot)
	sim.deploy(side, ["cavalry"], sim.ground.open_near(_spot - _ahead(side) * sim.u(60.0)))

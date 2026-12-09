class_name RTCommander
extends RefCounted
## Who gives a side its orders in a real-time battle when the player doesn't. Every version
## is kept (RTCommanders), so they can be made to fight one another (tests/rt_tournament.gd).

var version := 0
var _think_in := 0.0


## Called every step; most versions decide twice a second.
func think(sim: RTSim, side: int, dt: float) -> void:
	_think_in -= dt
	if _think_in > 0.0:
		return
	_think_in = 0.5
	decide(sim, side)


func decide(_sim: RTSim, _side: int) -> void:
	pass


# --- helpers for every version ------------------------------------------------------

func _order(sim: RTSim, side: int, gr: String, order: String, at := Vector2.ZERO) -> void:
	var o: Dictionary = sim.orders[side][gr]
	if o["order"] != order or order == "move":
		sim.order(side, [gr], order, at)


func _form(sim: RTSim, side: int, gr: String, f: String) -> void:
	if sim.orders[side][gr]["formation"] != f:
		sim.formation(side, [gr], f)


func _fire(sim: RTSim, side: int, gr: String, on: bool) -> void:
	if sim.orders[side][gr]["fire"] != on:
		sim.toggle_fire(side, [gr])


func _skirmish(sim: RTSim, side: int, gr: String, on: bool) -> void:
	if sim.orders[side][gr]["skirmish"] != on:
		sim.toggle_skirmish(side, [gr])


func _ranged_power(sim: RTSim, side: int) -> float:
	var p := 0.0
	for gr in RTSim.GROUPS:
		p += float(sim.group_info(side, gr)["ranged"])
	return p

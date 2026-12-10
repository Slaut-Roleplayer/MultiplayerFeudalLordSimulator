class_name RTCommander
extends RefCounted
## Who gives a side its orders in a real-time battle when the player doesn't. Every version
## is kept (RTCommanders), so they can be made to fight one another (tests/rt_tournament.gd).

var version := 0
var _think_in := 0.0
var reads_ground := false # riders sent to wait somewhere are sent to open ground near it


## Called every step; most versions decide twice a second.
func think(sim: RTSim, side: int, dt: float) -> void:
	_think_in -= dt
	if _think_in > 0.0:
		return
	_think_in = 0.5
	decide(sim, side)


func decide(_sim: RTSim, _side: int) -> void:
	pass


## Before the fighting: place the side's groups (RTSim.deploy). Most versions leave them where
## they stand.
func deploy(_sim: RTSim, _side: int) -> void:
	pass


# --- helpers for every version ------------------------------------------------------

func _order(sim: RTSim, side: int, gr: String, order: String, at := Vector2.ZERO) -> void:
	if reads_ground and order == "move" and (gr == "cavalry" or gr == "missile_cavalry"):
		at = sim.ground.open_near(at)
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


## Whether riders could go from a to b without running into the enemy: no enemy man (but
## those of `except`) within `margin` of the way.
func _clear_path(sim: RTSim, side: int, a: Vector2, b: Vector2, except := "", margin := -1.0) -> bool:
	if margin < 0.0:
		margin = sim.u(90.0)
	for e in sim.soldiers:
		if e.side == side or not e.active() or e.group == except:
			continue
		if Geometry2D.get_closest_point_to_segment(e.pos, a, b).distance_to(e.pos) < margin:
			return false
	return true


func _inside(sim: RTSim, p: Vector2) -> Vector2:
	return p.clamp(Vector2(30, 30), sim.field - Vector2(30, 30))


## The high ground for a group to wait on: the highest open ground within `radius` of its
## place at the start, in its own side's part of the field (the first `depth` of it).
func _own_high_ground(sim: RTSim, side: int, gr: String, radius: float, depth := 0.42) -> Vector2:
	var w := sim.field.x * depth
	var part := Rect2(0.0, 0.0, w, sim.field.y) if side == 0 else Rect2(sim.field.x - w, 0.0, w, sim.field.y)
	return sim.ground.high_ground(sim._home(side, gr), radius, true, part)


## Where a side faces at the start.
func _ahead(side: int) -> Vector2:
	return Vector2.RIGHT if side == 0 else Vector2.LEFT

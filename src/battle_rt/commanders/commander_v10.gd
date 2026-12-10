class_name CommanderV10
extends RTCommander
## Version 10: version 4's hammer and anvil done again, after tracing why version 4 lost
## (tests/rt_trace.gd). Version 4's riders went for the enemy's archers whenever these stood
## away from his infantry, right through his whole army, and were cut down in the first
## twenty seconds; its infantry flipped between charging and re-forming each time the
## nearest enemy came and went, walking out of fights; and it steered by group centres that
## each fresh wave dragged back to the edge (the battle now gives the middle man's place).
## Here everything is version 9 but the riders:
## - they wait on their wing, beside the infantry, out of the way;
## - enemy riders coming at them, the archers or the infantry: they meet them;
## - the enemy's infantry locked with mine: they go round wide on their wing and charge it
##   from behind;
## - his archers still shooting, with no enemy in the way and his riders busy or weaker:
##   they ride them down;
## - when the enemy wavers, or the infantry is gone, they charge.
## Once the infantry charges it keeps charging; once the riders go in, they see it through.

var _committed := false
var _hammer := "wait" # wait, round (going wide), strike, meet, raid


func _init() -> void:
	version = 10


func decide(sim: RTSim, side: int) -> void:
	var foe := 1 - side
	var inf: Dictionary = sim.group_info(side, "infantry")
	var near: Array = sim.nearest_enemy_to(side, inf["centre"])
	var outshot := _ranged_power(sim, foe) > _ranged_power(sim, side) * 1.2
	var wavering: bool = sim.morale[foe] < 40.0
	# the anvil (version 9's infantry, but once it goes in it stays in)
	if wavering or float(near[1]) < 130.0 or (outshot and sim.time > 4.0) or sim.time > 60.0 or int(inf["men"]) == 0:
		_committed = true
	if _committed:
		_form(sim, side, "infantry", "line")
		_order(sim, side, "infantry", "charge")
	else:
		_form(sim, side, "infantry", "shieldwall")
		_order(sim, side, "infantry", "hold")
	# archers and horse archers: version 9's
	_fire(sim, side, "missile", true)
	var arch: Dictionary = sim.group_info(side, "missile")
	if float(arch["ammo"]) <= 0.05 or wavering or sim.time > 180.0:
		_order(sim, side, "missile", "charge")
	if sim.time >= float(sim.r["enemy_charge_after"]):
		_fire(sim, side, "missile_cavalry", true)
		_order(sim, side, "missile_cavalry", "charge")
	_riders(sim, side, wavering)


func _riders(sim: RTSim, side: int, wavering: bool) -> void:
	var foe := 1 - side
	var cav: Dictionary = sim.group_info(side, "cavalry")
	if int(cav["men"]) == 0:
		return
	_form(sim, side, "cavalry", "wedge")
	var inf: Dictionary = sim.group_info(side, "infantry")
	var arch: Dictionary = sim.group_info(side, "missile")
	var their_inf: Dictionary = sim.group_info(foe, "infantry")
	var their_cav: Dictionary = sim.group_info(foe, "cavalry")
	var their_arch: Dictionary = sim.group_info(foe, "missile")
	if wavering or int(inf["men"]) == 0 or (int(their_inf["men"]) == 0 and int(their_cav["men"]) == 0 and int(their_arch["men"]) == 0):
		_order(sim, side, "cavalry", "charge")
		return
	var c: Vector2 = cav["centre"]
	var mine: Vector2 = inf["centre"]
	var theirs: Vector2 = their_inf["centre"] if int(their_inf["men"]) > 0 else sim._enemy_centre(side)
	var fwd := (theirs - mine).normalized() if theirs != mine else (Vector2.RIGHT if side == 0 else Vector2.LEFT)
	var wing := Vector2(-fwd.y, fwd.x)
	if wing.dot(c - mine) < 0.0:
		wing = -wing # the wing they stand on
	# a strike under way is seen through while its target stands
	if _hammer == "strike" and int(their_inf["men"]) > 0:
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("infantry"), 0))
		return
	if _hammer == "raid" and int(their_arch["men"]) > 0:
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("missile"), 0))
		return
	# enemy riders free and coming close: meet them
	if int(their_cav["men"]) > 0 and int(their_cav["engaged"]) < int(their_cav["men"]) / 2:
		var tc: Vector2 = their_cav["centre"]
		if _threatens(sim, side, tc, c, mine, arch):
			_hammer = "meet"
			_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("cavalry"), 0))
			return
	if _hammer == "meet":
		_hammer = "wait"
	# his archers still shooting, the way clear, his riders busy or weaker: ride them down
	if int(their_arch["men"]) > 0 and float(their_arch["ammo"]) > 0.1 \
			and (int(their_cav["men"]) == 0 or int(their_cav["engaged"]) > int(their_cav["men"]) / 2 or float(their_cav["power"]) < float(cav["power"]) * 0.5) \
			and _clear_path(sim, side, c, their_arch["centre"], "missile"):
		_hammer = "raid"
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("missile"), 0))
		return
	# his infantry locked with mine: round on the wing, then into his back
	var locked: bool = int(their_inf["men"]) > 0 and int(their_inf["engaged"]) >= maxi(3, int(their_inf["men"]) / 4)
	if locked:
		var half := minf(30.0, float(their_inf["men"])) * float(sim.r["formations"]["line"]["spacing"]) * 0.5
		var round_at := _inside(sim, theirs + wing * (half + sim.u(140.0)))
		var behind := _inside(sim, theirs + fwd * sim.u(110.0) + wing * (half * 0.5))
		if _hammer != "round":
			_hammer = "round"
		if fwd.dot(c - theirs) > sim.u(40.0) or c.distance_to(behind) < sim.u(120.0):
			_hammer = "strike"
			_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("infantry"), 0))
		elif c.distance_to(round_at) < sim.u(90.0) or wing.dot(c - theirs) > half + sim.u(60.0):
			_order(sim, side, "cavalry", "move", behind)
		else:
			_order(sim, side, "cavalry", "move", round_at)
		return
	# otherwise wait on the wing, beside the infantry
	_hammer = "wait"
	_order(sim, side, "cavalry", "move", _inside(sim, mine + wing * sim.u(240.0) - fwd * sim.u(30.0)))


## Whether enemy riders at `tc` threaten my riders, infantry or archers.
func _threatens(sim: RTSim, _side: int, tc: Vector2, c: Vector2, mine: Vector2, arch: Dictionary) -> bool:
	return tc.distance_to(c) < sim.u(220.0) or tc.distance_to(mine) < sim.u(200.0) or (int(arch["men"]) > 0 and tc.distance_to(arch["centre"]) < sim.u(200.0))

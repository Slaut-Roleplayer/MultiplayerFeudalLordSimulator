class_name CommanderV21
extends CommanderV18
## Version 21, the archer screen. With more archers than the enemy has bows (his foot and
## horse archers together, at least 1.3 times), and arrows left, he doesn't walk into a
## fight: his archers go forward in loose order (few of the enemy's arrows find a man in it)
## and shoot, his archers first, keeping their distance from whoever comes at them; his
## infantry waits in a shield wall out of reach of the enemy's bows (stand_off metres from
## the enemy's nearest foot) yet close behind the archers, his riders on their flank, ready
## to ride down riders who go for the archers. It never steps back: if the enemy comes on, it
## stands. When enemy foot come close to the archers, or enough riders within a gallop of
## them, the archers fall back behind the infantry and shoot over it; the infantry receives
## the enemy and goes in when he is upon it. When the enemy wavers, everyone goes in. Without the
## archers to do it, he fights as version 18.

const STAND_OFF := 230.0 # metres: beyond a bow's reach on level ground, lobbed arrows included
const SUPPORT := 80.0 # metres behind the archers the infantry keeps
const FALL_BACK_FOOT := 70.0 # metres: enemy foot this close, the archers fall back
const FALL_BACK_HORSE := 260.0 # metres: enemy riders this close (about half a minute at a gallop)...
const RIDERS_SHARE := 0.15 # ...at least this many for each archer (and at least 5)

var _in := false # his infantry has gone in (the screen's own, not version 18's clock)


func _init() -> void:
	version = 21


func decide(sim: RTSim, side: int) -> void:
	var foe := 1 - side
	var arch: Dictionary = sim.group_info(side, "missile")
	var wavering: bool = sim.morale[foe] < 40.0
	var theirs := _ranged_power(sim, foe)
	var screen: bool = int(arch["men"]) >= 5 and float(arch["ammo"]) > 0.05 and not wavering \
		and float(arch["ranged"]) >= theirs * 1.3
	if not screen:
		_committed = _committed or _in
		super.decide(sim, side)
		return
	if _spot == Vector2.INF:
		_spot = _own_high_ground(sim, side, "infantry", sim.u(320.0))
		_arch_spot = sim.ground.high_ground(_spot - _ahead(side) * sim.u(70.0), sim.u(110.0))
	var inf: Dictionary = sim.group_info(side, "infantry")
	var mine: Vector2 = inf["centre"] if int(inf["men"]) > 0 else _spot
	var at: Vector2 = arch["centre"]
	# what threatens the archers: the nearest enemy who fights hand to hand, on foot or riding
	var foot := INF
	var riders := 0 # enemy riders within FALL_BACK_HORSE of the archers
	var foot_at := Vector2.INF
	for e in sim._alive[foe]:
		if e.weapon == "ranged" or not sim.knows(side, e):
			continue
		var d: float = e.pos.distance_to(at)
		if e.mounted:
			if d < FALL_BACK_HORSE:
				riders += 1
		elif d < foot:
			foot = d
			foot_at = e.pos
	var near: Array = sim.nearest_enemy_to(side, at)
	var enemy_at: Vector2 = (near[0] as RTSoldier).pos if near[0] != null else sim._enemy_centre(side)
	var fwd := (enemy_at - mine).normalized() if enemy_at != mine else _ahead(side)
	# the archers: forward, loose, shooting, his archers first; back behind the line when foot
	# come within FALL_BACK_FOOT of them or riders within FALL_BACK_HORSE
	_form(sim, side, "missile", "loose")
	_fire(sim, side, "missile", true)
	_skirmish(sim, side, "missile", true)
	# a handful of riders don't send them back (the riders of his own see to them)
	var back := foot < FALL_BACK_FOOT or riders >= maxi(5, int(int(arch["men"]) * RIDERS_SHARE))
	# no further ahead than the infantry can follow: they wait (still shooting) for it
	var waits := int(inf["men"]) > 0 and mine.distance_to(at) > SUPPORT * 2.0
	if back:
		var behind := _inside(sim, mine - fwd * 40.0)
		# once behind the line they stand and shoot over it
		_order(sim, side, "missile", "hold" if at.distance_to(behind) < 30.0 else "move", behind)
	elif waits:
		_order(sim, side, "missile", "hold")
	else:
		var their_arch: Dictionary = sim.group_info(foe, "missile")
		var mark := "missile" if int(their_arch["men"]) > 0 else ("missile_cavalry" if int(sim.group_info(foe, "missile_cavalry")["men"]) > 0 else "infantry")
		_order(sim, side, "missile", "engage", Vector2(RTSim.GROUPS.find(mark), 0))
	# the infantry: close behind the archers (SUPPORT metres) but no nearer the enemy's foot
	# than STAND_OFF, in a shield wall; in when the enemy is upon it
	if int(inf["men"]) > 0:
		var foe_near: Array = sim.nearest_enemy_to(side, mine)
		if float(foe_near[1]) < sim.u(130.0):
			_in = true
		if _in:
			_form(sim, side, "infantry", "line")
			_order(sim, side, "infantry", "charge")
		else:
			var hold := at - fwd * SUPPORT
			if foot_at != Vector2.INF and hold.distance_to(foot_at) < STAND_OFF:
				hold = foot_at + (hold - foot_at).normalized() * STAND_OFF
			# it never gives ground: an enemy who comes on is received where it stands
			if (hold - mine).dot(fwd) < 0.0:
				hold = mine
			# marching in line, standing in a shield wall
			_form(sim, side, "infantry", "line" if mine.distance_to(hold) > 30.0 else "shieldwall")
			_order(sim, side, "infantry", "move", _inside(sim, hold))
	# horse archers: as version 13 (they skirmish)
	_fire(sim, side, "missile_cavalry", true)
	_skirmish(sim, side, "missile_cavalry", true)
	if sim.time >= float(sim.r["enemy_charge_after"]):
		_order(sim, side, "missile_cavalry", "charge")
	# riders: beside the infantry; they meet riders coming at the archers or the infantry
	var cav: Dictionary = sim.group_info(side, "cavalry")
	if int(cav["men"]) == 0:
		return
	_form(sim, side, "cavalry", "wedge")
	var their_cav: Dictionary = sim.group_info(foe, "cavalry")
	if int(their_cav["men"]) > 0 and _threatens(sim, side, their_cav["centre"], cav["centre"], mine, arch):
		_order(sim, side, "cavalry", "engage", Vector2(RTSim.GROUPS.find("cavalry"), 0))
		return
	var wing := Vector2(-fwd.y, fwd.x)
	_order(sim, side, "cavalry", "move", _inside(sim, (at + mine) * 0.5 + wing * 70.0))

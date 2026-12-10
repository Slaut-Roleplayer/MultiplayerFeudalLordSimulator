class_name CommanderV13
extends CommanderV10
## Version 13, after battles stopped having waves (each side fields its men once). Version 10
## then beat 4, 9, 11 and 12 often, but lost 6 of 8 to version 1: traced, where the enemy had
## many riders they ran down its horse archers, then fell on its infantry (charging in a
## line) while its own riders waited on the wing, and arrived too late. Here, version 10, but:
## - its riders meet enemy riders as soon as these head for any of its groups (within 380);
## - its horse archers skirmish (keep their distance and shoot) instead of charging;
## - its infantry forms a square while free enemy riders are close (a square has no flank or
##   rear), and goes back to its shield wall or its charge once they are gone or held.


func _init() -> void:
	version = 13


func decide(sim: RTSim, side: int) -> void:
	super.decide(sim, side)
	var foe := 1 - side
	var inf: Dictionary = sim.group_info(side, "infantry")
	var their_cav: Dictionary = sim.group_info(foe, "cavalry")
	var free := int(their_cav["men"]) - int(their_cav["engaged"])
	if int(their_cav["men"]) > 0 and free > int(their_cav["men"]) / 2 and sim.morale[foe] >= 40.0 \
			and Vector2(their_cav["centre"]).distance_to(inf["centre"]) < sim.u(160.0):
		_form(sim, side, "infantry", "square")
		_order(sim, side, "infantry", "hold")
	if sim.time >= float(sim.r["enemy_charge_after"]):
		_skirmish(sim, side, "missile_cavalry", sim.morale[foe] >= 40.0)


func _threatens(sim: RTSim, side: int, tc: Vector2, c: Vector2, mine: Vector2, arch: Dictionary) -> bool:
	if tc.distance_to(c) < sim.u(380.0) or tc.distance_to(mine) < sim.u(380.0) or (int(arch["men"]) > 0 and tc.distance_to(arch["centre"]) < sim.u(380.0)):
		return true
	var ha: Dictionary = sim.group_info(side, "missile_cavalry")
	return int(ha["men"]) > 0 and tc.distance_to(ha["centre"]) < sim.u(380.0)

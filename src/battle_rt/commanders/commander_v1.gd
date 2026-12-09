class_name CommanderV1
extends RTCommander
## Version 1, the first: archers shoot from where they stand; after a few seconds everyone
## else charges.


func _init() -> void:
	version = 1


func decide(sim: RTSim, side: int) -> void:
	if sim.time >= float(sim.r["enemy_charge_after"]):
		for gr in ["infantry", "cavalry", "missile_cavalry"]:
			_order(sim, side, gr, "charge")

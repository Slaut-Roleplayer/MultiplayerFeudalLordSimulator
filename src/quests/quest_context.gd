class_name QuestContext
extends RefCounted
## What a quest can reach: the world, the player and his band, and a way to tell him things.

var sim: WorldSim
var player: Hero
var band: Group
var rng: RandomNumberGenerator
var log_line: Callable # func(line: String): to the journal and the status bar


func hours() -> float:
	return sim.hours


func tell(line: String) -> void:
	if log_line.is_valid():
		log_line.call(line)

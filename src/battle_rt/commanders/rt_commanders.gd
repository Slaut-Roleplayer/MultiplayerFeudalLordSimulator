class_name RTCommanders
extends RefCounted
## Every version of the enemy commander, kept so they can fight one another
## (tests/rt_tournament.gd). The latest one leads the enemy in the game.

const LATEST := 13


static func make(version: int) -> RTCommander:
	match version:
		1:
			return CommanderV1.new()
		2:
			return CommanderV2.new()
		3:
			return CommanderV3.new()
		4:
			return CommanderV4.new()
		5:
			return CommanderV5.new()
		6:
			return CommanderV6.new()
		7:
			return CommanderV7.new()
		8:
			return CommanderV8.new()
		9:
			return CommanderV9.new()
		10:
			return CommanderV10.new()
		11:
			return CommanderV11.new()
		12:
			return CommanderV12.new()
		13:
			return CommanderV13.new()
	return CommanderV9.new()

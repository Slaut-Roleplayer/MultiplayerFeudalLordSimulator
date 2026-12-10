class_name RTCommanders
extends RefCounted
## Every version of the enemy commander, kept so they can fight one another
## (tests/rt_tournament.gd, tests/rt_versus.gd). Which leads an enemy army in the game is
## for_army's choice (realtime.json "generals"); LATEST leads the player's men when the hero
## fights on his own (tests).

const LATEST := 13


## The general for an army fielding `picks` (unit key -> men) under `leader`: the riders'
## general for an army mostly of riders, else the personality his traits make him.
static func for_army(units: UnitDB, picks: Dictionary, leader: Hero) -> int:
	var g: Dictionary = RTSim.rules()["generals"]
	var men := 0
	var riders := 0
	for k in picks:
		men += int(picks[k])
		if units.unit(k)["mounted"]:
			riders += int(picks[k])
	if men > 0 and float(riders) / men >= float(g["riders"]["riders_share"]):
		return int(g["riders"]["commander"])
	var best := int(g["default"])
	var most := 0
	var tie := false
	if leader != null:
		for p in g["personalities"]:
			var n := 0
			for t in p["traits"]:
				if t in leader.traits:
					n += 1
			if n > most:
				most = n
				best = int(p["commander"])
				tie = false
			elif n == most and n > 0:
				tie = true
	return int(g["default"]) if tie else best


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
		14:
			return CommanderV14.new()
		15:
			return CommanderV15.new()
		16:
			return CommanderV16.new()
		17:
			return CommanderV17.new()
		18:
			return CommanderV18.new()
		19:
			return CommanderV19.new()
		20:
			return CommanderV20.new()
		21:
			return CommanderV21.new()
	return CommanderV9.new()


## What the player is told of the enemy's general: his personality, by version.
static func describe(version: int) -> String:
	var g: Dictionary = RTSim.rules()["generals"]
	if version == int(g["riders"]["commander"]):
		return "a riders' general"
	for p in g["personalities"]:
		if int(p["commander"]) == version:
			var n := String(p["name"])
			return ("an " if n[0] in "aeiou" else "a ") + n + " general"
	return "a general"

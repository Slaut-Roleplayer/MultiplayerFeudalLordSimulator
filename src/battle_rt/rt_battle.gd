class_name RTBattle
extends RefCounted
## A real-time battle between the player's band and an enemy, fought in clashes (RTSim).
## Before each clash the player picks the men he fields (the enemy fields his by share, up
## to their caps: RTSim.field_caps). After it the beaten side's spirits fall and the
## victor's rise; the enemy fights on while his fit men are strong enough (realtime.json
## "between"), else he runs and is pursued; the player chooses to fight another clash or to
## withdraw, and is pursued. The report has the same shape as TacticalBattle's, for
## WorldSim.finish_battle, with every clash's fallen counted.

var me: Group
var foe: Group
var units: UnitDB
var world: WorldData
var rng: RandomNumberGenerator
var player: Hero
var sim: RTSim # the clash being fought, or the last one
var clashes := 0
var lost := [0, 0]
var hurt := [0, 0]
var start := [0, 0]
var log: Array[String] = []
var state := "pick" # pick (the player picks his men), fighting, between, done
var report := {}
var hero_down := false # struck down in a clash: he sits out the rest
var field_kind := "" # force a kind of ground (tests, --field); else the map's
var field_rough := false
var ground: BattleTerrain # the field, the same for every clash
var siege := {} # an assault on a besieged settlement (the campaign map's _siege_spec): its defences on the field
var commander := 0 # the enemy's version; 0: as his army and his leader make it (RTCommanders.for_army)


func setup(p_me: Group, p_foe: Group, p_units: UnitDB, p_world: WorldData, p_rng: RandomNumberGenerator, p_player: Hero = null) -> void:
	me = p_me
	foe = p_foe
	units = p_units
	world = p_world
	rng = p_rng
	player = p_player
	start = [me.fit_count(), foe.fit_count()]


## The field the clashes are fought on (made once, for the picking screen and every clash).
func field() -> BattleTerrain:
	if ground == null:
		var probe := RTSim.new()
		probe.r = RTSim.rules()
		var size := Vector2(float(probe.r["field"][0]), float(probe.r["field"][1]))
		var at := (me.pos + foe.pos) * 0.5
		var kr := BattleTerrain.kind_at(world, at)
		var kind: String = field_kind if field_kind != "" else kr[0]
		var rough: bool = field_rough if field_kind != "" else kr[1]
		# no river through a siege: the settlement's own water (moats, lakes, the sea) is its own
		ground = BattleTerrain.make(kind, rough, size, int(at.x) * 7919 + int(at.y) * 104729, kr[2] if siege.is_empty() else 0)
		if not siege.is_empty():
			SiegeField.build(ground, siege, size, float(probe.r["start_apart"]))
	return ground


## How many men each side may field in the next clash.
func caps() -> Array:
	return RTSim.field_caps(me.fit_count(), foe.fit_count())


## The next clash, with the men the player picked (unit key -> men; empty: by share).
func clash(picks: Dictionary) -> RTSim:
	var cap: int = caps()[0]
	var mine := {}
	var n := 0
	for k in picks:
		var c := mini(int(picks[k]), mini(me.fit(k), cap - n))
		if c > 0:
			mine[k] = c
			n += c
	sim = RTSim.new()
	sim.ground = field()
	sim.setup(me, foe, units, world, rng, null if hero_down else player, [mine, {}])
	if commander > 0:
		sim.commanders[1] = RTCommanders.make(commander)
	if sim.siege != null:
		# the defenders hold their walls; the sight of them weighs on the attackers
		sim.commanders[1] = SiegeDefence.new()
		sim.commanders[1].deploy(sim, 1)
		sim.morale[0] -= sim.siege.fear
		sim.log.append("They hold %s behind %s." % [world.by_id[int(siege["id"])]["name"] if world.by_id.has(int(siege.get("id", -1))) else "their settlement", siege.get("kind", "their defences")])
	clashes += 1
	state = "fighting"
	return sim


## The clash is over: count it, and either end the battle or wait for the player.
func clash_over() -> void:
	var rep := sim.report
	for s in 2:
		lost[s] += int(rep["lost"][s])
		hurt[s] += int(rep["wounded"][s])
	log.append("Clash %d: %s (you lost %d, they lost %d)." % [clashes,
		"you win it" if rep["winner"] == 0 else ("they win it" if rep["winner"] == 1 else "both sides draw off"), rep["lost"][0], rep["lost"][1]])
	if sim.hero != null and not sim.hero.alive:
		hero_down = true
	if rep.get("retreat", false):
		end(1, 0, true)
		return
	var b: Dictionary = RTSim.rules()["between"]
	var w: int = rep["winner"]
	if w >= 0:
		var gs := [me, foe]
		gs[w].morale = clampf(gs[w].morale + float(b["winner"]), 0.0, 100.0)
		gs[1 - w].morale = clampf(gs[1 - w].morale + float(b["loser"]), 0.0, 100.0)
	if foe.fit_count() == 0:
		end(0, 1)
	elif me.fit_count() == 0:
		end(1, 0)
	elif not enemy_fights_on():
		log.append("%s will not fight another clash." % foe.name)
		end(0, 1)
	else:
		state = "between"


## Whether the enemy would fight another clash: his fit men strong enough against the player's.
func enemy_fights_on() -> bool:
	return foe.fit_count() > 0 and foe.strength(units) >= me.strength(units) * float(RTSim.rules()["between"]["fights_on_at"])


## The player leaves the field: the enemy holds it, and cuts down what he can.
func withdraw() -> void:
	end(1, 0, true)


func end(winner: int, routed: int, retreat := false) -> void:
	state = "done"
	if routed >= 0:
		var res := Battle.pursue([me, foe][routed], [me, foe][1 - routed], units, rng)
		lost[routed] += res[0]
		hurt[routed] += res[1]
		if retreat:
			log.append("You withdraw; %d more fall as you go." % res[0])
		else:
			log.append(("Your band breaks and runs; %d more fall in the rout." if routed == 0 else "They break and run; %d more fall in the rout.") % res[0])
	report = {"winner": winner, "lost": lost, "wounded": hurt, "routed": routed, "terrain": sim.terrain.get("name", "") if sim != null else "",
		"log": log, "start": start, "retreat": retreat, "clashes": clashes}


## Clash after clash with the men picked by share, until the battle ends (tests, --rt).
func run_out(hero_ai := true, seconds := 1800.0, most_clashes := 20) -> void:
	while state != "done":
		var s := clash({})
		s.hero_ai = hero_ai
		for i in int(seconds * 30.0):
			s.step(1.0 / 30.0)
			if s.state == "done":
				break
		if s.state != "done":
			s.finish(-1, -1)
		clash_over()
		if state == "between" and clashes >= most_clashes:
			end(-1, -1)

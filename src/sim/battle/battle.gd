class_name Battle
extends RefCounted
## Automatic battles between two groups (rules in data/battle/battle.json).
##
## distant(): far from the player, nobody watches: one roll on strength.
## close(): near the player or with the player in it: round by round, with the terrain of
##   the battle hex, archers shooting first, spearmen against riders, and morale that breaks.
##
## Both return a report: {"winner": 0 or 1 (-1 if both drew off), "lost": [men, men],
## "routed": side that fled or -1, "terrain": name, "log": [lines]} and take the dead out of
## the groups (their equipment stays with the group: Group._trim).

const PATH := "res://data/battle/battle.json"

static var _rules := {}


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _rules


## Is a fight close enough to the player to be fought out round by round?
static func is_close(world: WorldData, a: Group, b: Group, player_pos: Vector2) -> bool:
	var reach := float(rules()["close_range_hexes"]) * world.hex.squash * world.hex.unit
	return a.pos.distance_to(player_pos) < reach or b.pos.distance_to(player_pos) < reach


# --- A: far away -------------------------------------------------------------------------

static func distant(a: Group, b: Group, units: UnitDB, rng: RandomNumberGenerator) -> Dictionary:
	var r: Dictionary = rules()["distant"]
	var sa := a.strength(units) * (1.0 + rng.randf_range(-1.0, 1.0) * float(r["luck"]))
	var sb := b.strength(units) * (1.0 + rng.randf_range(-1.0, 1.0) * float(r["luck"]))
	var w := 0 if sa >= sb else 1
	var groups := [a, b]
	var ratio := minf(sa, sb) / maxf(maxf(sa, sb), 0.001)
	var lost := [0, 0]
	var ll: Array = r["loser_losses"]
	lost[1 - w] = _kill_share(groups[1 - w], units, rng.randf_range(float(ll[0]), float(ll[1])), rng)
	lost[w] = _kill_share(groups[w], units, float(r["winner_losses"]) * ratio, rng)
	return {"winner": w, "lost": lost, "routed": 1 - w, "terrain": "", "log": []}


# --- B: close by -------------------------------------------------------------------------

static func close(a: Group, b: Group, units: UnitDB, world: WorldData, rng: RandomNumberGenerator) -> Dictionary:
	var r: Dictionary = rules()["close"]
	var groups := [a, b]
	var ter := terrain_at(world, (a.pos + b.pos) * 0.5)
	var log: Array[String] = []
	log.append("The battle is fought on %s." % ter["name"])
	var morale := [_morale(a, units), _morale(b, units)]
	var start := [a.troop_count(), b.troop_count()]
	var lost := [0, 0]
	var saved := [0, 0]
	var save_p := [float(r["surgery_per_level"]) * a.party_skill("surgery"), float(r["surgery_per_level"]) * b.party_skill("surgery")]
	var routed := -1
	var rounds := int(r["rounds"])
	for rd in rounds:
		var power := [_power(a, b, units, ter, rd == 0), _power(b, a, units, ter, rd == 0)]
		if power[0] <= 0.0 and power[1] <= 0.0:
			if rd == 0:
				continue # no archers on either side: straight to the melee
			break
		var dead := [0, 0]
		for s in 2:
			var foe: Group = groups[1 - s]
			var per_man := foe.strength(units) / maxf(1.0, foe.troop_count() + foe.heroes.size())
			var kills := float(power[s]) * float(r["kill_rate"]) / maxf(per_man, 0.5)
			var res := _kill(foe, units, kills, rng, save_p[1 - s])
			dead[1 - s] = res[0]
			saved[1 - s] += res[1]
		for s in 2:
			lost[s] += dead[s]
			var men := maxi(1, int(groups[s].troop_count()) + int(dead[s]))
			morale[s] -= float(r["morale_loss_per_loss"]) * float(dead[s]) / men
		var phase := "Volleys" if rd == 0 else "Round %d" % rd
		log.append("%s: %s lose %d, %s lose %d." % [phase, a.name, dead[0], b.name, dead[1]])
		var broke := [morale[0] < float(r["rout_at"]) or a.troop_count() == 0, morale[1] < float(r["rout_at"]) or b.troop_count() == 0]
		if broke[0] or broke[1]:
			if broke[0] and broke[1]:
				routed = 0 if morale[0] < morale[1] else 1
			else:
				routed = 0 if broke[0] else 1
			break
	var winner := -1
	if routed >= 0:
		winner = 1 - routed
		var fled: Group = groups[routed]
		var chasers: Group = groups[winner]
		var share := float(r["pursuit"]) + float(r["pursuit_per_rider_share"]) * _rider_share(chasers, units)
		var res := _kill(fled, units, fled.troop_count() * clampf(share, 0.0, 1.0), rng, save_p[routed])
		var caught: int = res[0]
		saved[routed] += res[1]
		lost[routed] += caught
		log.append("%s break and run; %d more are cut down in the rout." % [fled.name, caught])
	else:
		log.append("Night falls and both sides draw off.")
	for s in 2:
		if saved[s] > 0:
			log.append("%s's surgeons save %d of the fallen." % [groups[s].name, saved[s]])
	return {"winner": winner, "lost": lost, "routed": routed, "terrain": ter["name"], "log": log, "start": start}


## The terrain of a battle: {name, ranged, mounted}.
static func terrain_at(world: WorldData, p: Vector2) -> Dictionary:
	var t: Dictionary = rules()["terrain"]
	var h := world.hex.id_at(p)
	if h < 0:
		return t["open"]
	var cost := float(world.terrain[h])
	if cost >= float(t["rough_cost"]):
		return t["rough"]
	var b := int(world.biome[h])
	for kind in t["biomes"]:
		for v in t["biomes"][kind]:
			if int(v) == b:
				return t[kind]
	return t["open"]


## A side's fighting power this round: archers at full power in the opening volleys and at a
## fraction afterwards; riders and archers scaled by terrain; spearmen raised against riders.
static func _power(side: Group, foe: Group, units: UnitDB, ter: Dictionary, volley: bool) -> float:
	var r: Dictionary = rules()["close"]
	var riders := _rider_share(foe, units)
	var p := 0.0
	for k in side.troops:
		var u := units.unit(k)
		var s := side.stack_strength(units, k)
		if u["mounted"]:
			s *= float(ter["mounted"])
		if u["type"] == "archer":
			s *= float(ter["ranged"]) * (1.0 if volley else float(r["ranged_in_melee"]))
		elif volley:
			s = 0.0 # only archers shoot
		elif u["type"] == "spearman":
			s *= 1.0 + float(r["spears_vs_riders"]) * riders
		p += s
	if not volley:
		p += side.heroes.size() * 20.0
	return p


static func _rider_share(g: Group, units: UnitDB) -> float:
	var n := g.troop_count()
	if n == 0:
		return 0.0
	var m := 0
	for k in g.troops:
		if units.unit(k)["mounted"]:
			m += int(g.troops[k])
	return float(m) / n


## Starting morale: better with a leader's Leadership and with seasoned men.
static func _morale(g: Group, units: UnitDB) -> float:
	var r: Dictionary = rules()["close"]
	var rank := 0.0
	var n := g.troop_count()
	for k in g.troops:
		rank += units.unit(k)["rank"] * int(g.troops[k])
	if n > 0:
		rank /= n
	return float(r["morale_start"]) + float(r["morale_per_leadership"]) * g.party_skill("leadership") + float(r["morale_per_rank"]) * rank


# --- casualties --------------------------------------------------------------------------

static func _kill_share(g: Group, units: UnitDB, share: float, rng: RandomNumberGenerator) -> int:
	return _kill(g, units, g.troop_count() * clampf(share, 0.0, 1.0), rng)[0]


## About `n` men fall, spread over the group's stacks by size (fractions by chance); each has
## a chance `save_p` of being saved by the surgeons and staying. Returns [dead, saved].
static func _kill(g: Group, units: UnitDB, n: float, rng: RandomNumberGenerator, save_p := 0.0) -> Array:
	var total := g.troop_count()
	if total == 0 or n <= 0.0:
		return [0, 0]
	n = minf(n, total)
	var dead := 0
	var saved := 0
	for k in g.troops.keys():
		var have := int(g.troops[k])
		var want := n * have / total
		var d := mini(have, int(want) + (1 if rng.randf() < want - floorf(want) else 0))
		var s := 0
		for i in d:
			if rng.randf() < save_p:
				s += 1
		d -= s
		saved += s
		if d > 0:
			g.remove_men(units, k, d)
			dead += d
	return [dead, saved]

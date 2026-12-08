class_name TacticalBattle
extends RefCounted
## The player's battles (case C; rules and event cards in data/battle/tactical.json).
##
## A battle opens with the archers' volleys, then goes round by round. Before a round an event
## may come up (rain, a champion's challenge, a gap in their line...) with choices: some act
## at once, some call for a d20 roll — the best hero's skill + attribute/4 against a
## difficulty. Then the player gives an order (advance, hold, charge, loose arrows, send the
## riders round, fall back) and the enemy picks one; the round is fought like Battle.close
## (terrain, unit types) with the orders and any lasting effects applied. Morale falls with
## losses; a side that breaks runs and is pursued.
##
## Drive it with start(), then, following `state`: choose(i) for "event", give_order(id) for
## "orders", until "done"; `report` then has the same shape as Battle.close's.

const PATH := "res://data/battle/tactical.json"

static var _rules := {}

var me: Group # the player's side (0)
var foe: Group # the other side (1)
var units: UnitDB
var world: WorldData
var rng: RandomNumberGenerator

var state := "start" # event, orders, done
var round := 0
var terrain := {}
var morale := [1.0, 1.0]
var start_men := [0, 0]
var lost := [0, 0] # fallen: dead and wounded
var hurt := [0, 0] # of the fallen, wounded
var mods: Array[Dictionary] = [] # {side: 0/1, what: all/ranged/mounted/melee, mult, rounds}
var event := {} # the event waiting for a choice
var log: Array[String] = []
var last_roll := {} # the last dice roll, for the screen
var report := {}
var enemy_order := ""
var _seen := {} # events that already came up


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _rules


func setup(p_me: Group, p_foe: Group, p_units: UnitDB, p_world: WorldData, p_rng: RandomNumberGenerator) -> void:
	me = p_me
	foe = p_foe
	units = p_units
	world = p_world
	rng = p_rng


func start() -> void:
	terrain = Battle.terrain_at(world, (me.pos + foe.pos) * 0.5)
	morale = [Battle._morale(me, units), Battle._morale(foe, units)]
	start_men = [me.fit_count(), foe.fit_count()]
	log.append("You face %s on %s." % [foe.name, terrain["name"]])
	if rules()["opening_volley"] and (_has(me, "archers") or _has(foe, "archers")):
		var v := {"all": 1.0, "ranged": 1.0, "melee": 0.0, "losses": 1.0}
		_fight(v, v, "Opening volleys")
		if _check_end():
			return
	_next()


# --- the flow ----------------------------------------------------------------------------

func _next() -> void:
	round += 1
	if round > int(rules()["max_rounds"]):
		_finish(-1, -1, "Dusk falls; both sides draw off.")
		return
	event = {}
	if rng.randf() < float(rules()["event_chance"]):
		event = _draw_event()
	state = "event" if not event.is_empty() else "orders"


## Picks an event that fits the moment, by weight.
func _draw_event() -> Dictionary:
	var pool := []
	var total := 0.0
	for e in rules()["events"]:
		if _seen.has(e["id"]):
			continue
		if e.has("terrain") and not terrain["name"] in e["terrain"]:
			continue
		if round < int(e.get("min_round", 0)):
			continue
		if e.has("own_morale_below") and morale[0] >= float(e["own_morale_below"]):
			continue
		if e.has("enemy_morale_below") and morale[1] >= float(e["enemy_morale_below"]):
			continue
		if e.has("own_has") and not _has(me, e["own_has"]):
			continue
		if e.has("enemy_has") and not _has(foe, e["enemy_has"]):
			continue
		pool.append(e)
		total += float(e["weight"])
	var x := rng.randf() * total
	for e in pool:
		x -= float(e["weight"])
		if x <= 0.0:
			_seen[e["id"]] = true
			return e
	return {}


## The event's choices, each with whether it can be taken now.
func choices() -> Array:
	var out := []
	for c in event.get("choices", []):
		var ok := true
		if c.has("needs") and not _has(me, c["needs"]):
			ok = false
		if c.has("cost_per_man") and me.gold < float(c["cost_per_man"]) * me.fit_count():
			ok = false
		out.append({"choice": c, "ok": ok, "hint": _hint(c)})
	return out


func choose(i: int) -> void:
	if state != "event":
		return
	var c: Dictionary = event["choices"][i]
	log.append("%s — %s." % [event["title"], c["text"]])
	if c.has("cost_per_man"):
		me.gold -= float(c["cost_per_man"]) * me.fit_count()
	_resolve_choice(c, 0)
	event = {}
	if _check_end():
		return
	state = "orders"


func orders() -> Array:
	var out := []
	for id in rules()["orders"]:
		var o: Dictionary = rules()["orders"][id]
		out.append({"id": id, "order": o, "ok": not o.has("needs") or _has(me, o["needs"]), "hint": _hint(o)})
	return out


func give_order(id: String) -> void:
	if state != "orders":
		return
	var o: Dictionary = rules()["orders"][id]
	log.append("Round %d: you order: %s." % [round, o["name"]])
	if o.has("roll"):
		_resolve_choice(o, 0)
		if state == "done":
			return
	enemy_order = _enemy_order()
	var eo: Dictionary = rules()["orders"][enemy_order]
	log.append("They %s." % eo["name"].to_lower())
	_fight(_order_factors(o), _order_factors(eo), "")
	# a charge that hurts more than it costs shakes the enemy
	for s in 2:
		var od: Dictionary = o if s == 0 else eo
		if od.has("shock") and _last_dead[1 - s] > _last_dead[s]:
			morale[1 - s] -= float(od["shock"])
		if od.has("morale"):
			morale[s] += float(od["morale"])
	_tick_mods()
	if _check_end():
		return
	_next()


# --- rolls and effects -------------------------------------------------------------------

## d20 + the best hero's skill + attribute/4 (+ proficiency/40) against the difficulty.
func roll(spec: Dictionary, side: int) -> Dictionary:
	var g: Group = me if side == 0 else foe
	var best := 0.0
	for h in g.heroes:
		var m := float(h.skill(spec["skill"])) + float(h.attribute(spec["attr"])) / 4.0
		if spec.has("proficiency"):
			m += float(h.proficiency(spec["proficiency"])) / 40.0
		best = maxf(best, m)
	var d := rng.randi_range(1, 20)
	var mod := int(floor(best))
	var total := d + mod
	var ok := d == 20 or (d != 1 and total >= int(spec["dc"]))
	return {"die": d, "mod": mod, "total": total, "dc": int(spec["dc"]), "ok": ok,
		"skill": CharacterRules.get_shared().skill_name(spec["skill"])}


func _resolve_choice(c: Dictionary, side: int) -> void:
	if c.has("roll"):
		last_roll = roll(c["roll"], side)
		log.append("   %s roll: %d + %d = %d against %d — %s." % [last_roll["skill"], last_roll["die"], last_roll["mod"],
			last_roll["total"], last_roll["dc"], "success" if last_roll["ok"] else "failure"])
		_apply(c["success"] if last_roll["ok"] else c["failure"], side)
	else:
		last_roll = {}
		_apply(c.get("effects", {}), side)


func _apply(fx: Dictionary, side: int) -> void:
	if fx.has("log"):
		log.append("   " + fx["log"])
	if fx.has("morale"):
		morale[side] += float(fx["morale"][0])
		morale[1 - side] += float(fx["morale"][1])
	if fx.has("power"):
		var p: Dictionary = fx["power"]
		var sides: Array = [side, 1 - side] if p["side"] == "both" else ([side] if p["side"] == "own" else [1 - side])
		for s in sides:
			mods.append({"side": s, "what": p["what"], "mult": float(p["mult"]), "rounds": int(p["rounds"])})
	if fx.has("losses"):
		var l: Dictionary = fx["losses"]
		var s: int = side if l["side"] == "own" else 1 - side
		var g: Group = me if s == 0 else foe
		var dead := _kill_what(g, l.get("what", "all"), float(l["share"]))
		lost[s] += dead
		if dead > 0:
			log.append("   %s lose %d men." % ["You" if s == 0 else foe.name, dead])
	if fx.has("hero_hp") and (me if side == 0 else foe).leader() != null:
		var h: Hero = (me if side == 0 else foe).leader()
		h.hp = maxi(1, h.hp + int(float(fx["hero_hp"]) * h.max_hp()))
	if fx.has("restore"):
		var back := mini(int(round(lost[side] * float(fx["restore"]))), (me if side == 0 else foe).wounded_count())
		if back > 0:
			_bring_back(me if side == 0 else foe, back)
			lost[side] -= back
			hurt[side] = maxi(0, hurt[side] - back)
			log.append("   %d of the fallen get up again." % back)
	if fx.get("end", "") == "retreat":
		_finish(-1, -1, "You leave the field." if side == 0 else "They leave the field.", true)


## Fallen men who get up again: wounded men back on their feet.
func _bring_back(g: Group, n: int) -> void:
	for k in g.wounded.keys():
		var m := mini(n, int(g.wounded[k]))
		g.wounded[k] = int(g.wounded[k]) - m
		if int(g.wounded[k]) <= 0:
			g.wounded.erase(k)
		n -= m
		if n <= 0:
			return


# --- the fighting ------------------------------------------------------------------------

var _last_dead := [0, 0]


func _order_factors(o: Dictionary) -> Dictionary:
	return {"all": float(o.get("power", 1.0)), "ranged": float(o.get("ranged", 0.4)), "melee": float(o.get("melee", 1.0)),
		"losses": float(o.get("losses", 1.0))}


## One exchange. f0/f1: each side's order factors.
func _fight(f0: Dictionary, f1: Dictionary, label: String) -> void:
	var r: Dictionary = Battle.rules()["close"]
	var groups := [me, foe]
	var f := [f0, f1]
	var power := [_power(0, f0), _power(1, f1)]
	var dead := [0, 0]
	for s in 2:
		var other: Group = groups[1 - s]
		var per_man := other.strength(units) / maxf(1.0, other.fit_count() + other.heroes.size())
		var kills := float(power[s]) * float(rules()["kill_rate"]) / maxf(per_man, 0.5) * float(f[1 - s].get("losses", 1.0))
		var res := Battle._kill(other, units, kills, rng, Battle.wound_share(other))
		dead[1 - s] = res[0]
		hurt[1 - s] += res[1]
	for s in 2:
		lost[s] += dead[s]
		var men := maxi(1, int(groups[s].fit_count()) + int(dead[s]))
		morale[s] -= float(rules()["morale_loss_per_loss"]) * float(dead[s]) / men
	_last_dead = dead
	log.append("%s you lose %d, they lose %d." % [(label + ":") if label != "" else "   Losses:", dead[0], dead[1]])


func _power(side: int, f: Dictionary) -> float:
	var r: Dictionary = Battle.rules()["close"]
	var g: Group = me if side == 0 else foe
	var other: Group = foe if side == 0 else me
	var riders := Battle._rider_share(other, units)
	var p := 0.0
	for k in g.troops:
		var u := units.unit(k)
		var s := g.stack_strength(units, k) * float(f["all"])
		if u["mounted"]:
			s *= float(terrain["mounted"])
		if u["type"] == "archer":
			s *= float(terrain["ranged"]) * float(f["ranged"])
		else:
			s *= float(f["melee"])
			if u["type"] == "spearman":
				s *= 1.0 + float(r["spears_vs_riders"]) * riders
		for m in mods:
			if m["side"] != side:
				continue
			var hit: bool = m["what"] == "all" or (m["what"] == "ranged" and u["type"] == "archer") \
				or (m["what"] == "mounted" and u["mounted"]) or (m["what"] == "melee" and u["type"] != "archer")
			if hit:
				s *= float(m["mult"])
		p += s
	if f["melee"] > 0.0:
		p += g.heroes.size() * 20.0
	return p


func _tick_mods() -> void:
	for m in mods:
		m["rounds"] = int(m["rounds"]) - 1
	mods = mods.filter(func(m: Dictionary) -> bool: return int(m["rounds"]) > 0)


func _kill_what(g: Group, what: String, share: float) -> int:
	var n := 0
	var wp := Battle.wound_share(g)
	var side := 0 if g == me else 1
	for k in g.troops.keys():
		var u := units.unit(k)
		if what == "mounted" and not u["mounted"]:
			continue
		var d := int(round(g.fit(k) * share))
		var w := 0
		for i in d:
			if rng.randf() < wp:
				w += 1
		g.wound(k, w)
		if d - w > 0:
			g.remove_men(units, k, d - w)
		hurt[side] += w
		n += d
	return n


## The enemy's order: shoot while it can, charge when much stronger, hold when shaken.
func _enemy_order() -> String:
	var ratio := _power(1, _order_factors({})) / maxf(1.0, _power(0, _order_factors({})))
	if morale[1] < 0.55:
		return "hold"
	if round <= 2 and _has(foe, "archers") and not _has_much(foe, "melee"):
		return "volley"
	if ratio > 1.4:
		return "charge"
	if ratio < 0.7:
		return "hold"
	return "advance"


func _has(g: Group, what: String) -> bool:
	for k in g.troops:
		var u := units.unit(k)
		if what == "archers" and u["type"] == "archer":
			return true
		if what == "riders" and u["mounted"]:
			return true
	return false


func _has_much(g: Group, what: String) -> bool:
	var n := 0
	for k in g.troops:
		if what == "melee" and units.unit(k)["type"] != "archer":
			n += int(g.troops[k])
	return n > g.fit_count() / 2


# --- the end -----------------------------------------------------------------------------

func _check_end() -> bool:
	if state == "done":
		return true
	var rout := float(Battle.rules()["close"]["rout_at"])
	var broke := [morale[0] < rout or me.fit_count() == 0, morale[1] < rout or foe.fit_count() == 0]
	if not broke[0] and not broke[1]:
		return false
	var routed: int = (0 if morale[0] < morale[1] else 1) if broke[0] and broke[1] else (0 if broke[0] else 1)
	var r: Dictionary = Battle.rules()["close"]
	var fled: Group = me if routed == 0 else foe
	var chasers: Group = foe if routed == 0 else me
	var share := float(r["pursuit"]) + float(r["pursuit_per_rider_share"]) * Battle._rider_share(chasers, units)
	var res := Battle._kill(fled, units, fled.fit_count() * share, rng, Battle.wound_share(fled))
	var caught: int = res[0]
	hurt[routed] += res[1]
	lost[routed] += caught
	_finish(1 - routed, routed, ("Your men break and run; %d more are cut down." if routed == 0 else "They break and run; %d more are cut down.") % caught)
	return true


func _finish(winner: int, routed: int, line: String, retreat := false) -> void:
	log.append(line)
	state = "done"
	if hurt[0] + hurt[1] > 0:
		log.append("Of the fallen, %d of yours and %d of theirs are only wounded." % [hurt[0], hurt[1]])
	report = {"winner": winner, "lost": lost, "wounded": hurt, "routed": routed, "terrain": terrain.get("name", ""), "log": log,
		"start": start_men, "retreat": retreat}


## Plain-language hint for a choice or order: what roll it needs.
func _hint(c: Dictionary) -> String:
	if not c.has("roll"):
		return ""
	var rr: Dictionary = c["roll"]
	return "%s roll, %d or more" % [CharacterRules.get_shared().skill_name(rr["skill"]), int(rr["dc"])]

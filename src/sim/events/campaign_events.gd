class_name CampaignEvents
extends RefCounted
## The events of the player's journey (cards in data/events/*.json; how to write them in
## docs/events.md).
##
## An event comes up on a trigger ("day": at midnight, "arrive": on reaching a settlement,
## "won"/"lost": after a battle, "chain": only when another event leads to it), if its
## conditions hold ("if"), drawn by weight and kept from repeating by a cooldown. It offers
## choices; a choice may need things ("needs": shown but greyed out), cost something, and
## call for a d20 roll (the best hero's skill + attribute/4 against a difficulty). Its outcome
## changes the band (effects), may set flags that other events look for, may lead to another
## event at once or some days later ("next", "next_in_days"), and may start a fight whose
## result leads on ("fight", "on_win", "on_loss").

const DIR := "res://data/events/"

var sim: WorldSim
var g: Group # the player's band
var player: Hero
var rng: RandomNumberGenerator

var cards := {} # id -> event
var flags := {} # flag -> true
var last_seen := {} # id -> day it last came up
var queued: Array[Dictionary] = [] # {id, day}
var context := {} # {culture, role, settlement name} where the band is


func setup(p_sim: WorldSim, p_group: Group, p_player: Hero, p_rng: RandomNumberGenerator) -> void:
	sim = p_sim
	g = p_group
	player = p_player
	rng = p_rng
	var dir := DirAccess.open(DIR)
	for f in dir.get_files():
		if f.ends_with(".json"):
			var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + f))
			for e in d["events"]:
				cards[e["id"]] = e


func today() -> int:
	return int(sim.hours / 24.0)


## The next event for a trigger, or {}: chained events that are due come first.
func draw(trigger: String, chance := 1.0) -> Dictionary:
	for q in queued:
		if int(q["day"]) <= today():
			queued.erase(q)
			var e: Dictionary = cards.get(q["id"], {})
			if not e.is_empty() and holds(e.get("if", {})):
				return _seen(e)
	if trigger == "chain" or rng.randf() >= chance:
		return {}
	var pool := []
	var total := 0.0
	for id in cards:
		var e: Dictionary = cards[id]
		if e.get("trigger", "day") != trigger:
			continue
		if last_seen.has(id) and (e.get("once", false) or today() - int(last_seen[id]) < int(e.get("cooldown_days", 20))):
			continue
		if not holds(e.get("if", {})):
			continue
		pool.append(e)
		total += float(e.get("weight", 1.0))
	var x := rng.randf() * total
	for e in pool:
		x -= float(e.get("weight", 1.0))
		if x <= 0.0:
			return _seen(e)
	return {}


func by_id(id: String) -> Dictionary:
	return _seen(cards[id]) if cards.has(id) else {}


func _seen(e: Dictionary) -> Dictionary:
	last_seen[e["id"]] = today()
	return e


# --- conditions ----------------------------------------------------------------------

func holds(c: Dictionary) -> bool:
	for k in c:
		var v = c[k]
		match k:
			"morale_below":
				if g.morale >= float(v): return false
			"morale_above":
				if g.morale <= float(v): return false
			"gold_at_least":
				if g.gold < float(v): return false
			"food_days_below":
				if Upkeep.days_of_food(g, sim.db) >= float(v): return false
			"men_at_least":
				if g.fit_count() < int(v): return false
			"men_below":
				if g.fit_count() >= int(v): return false
			"type_at_least":
				for t in v:
					if _fit_of_type(t) < int(v[t]): return false
			"mounted_at_least":
				if _fit_mounted() < int(v): return false
			"wounded_at_least":
				if g.wounded_count() < int(v): return false
			"prisoners_at_least":
				if g.prisoner_count() < int(v): return false
			"prisoners_per_man_at_least":
				if g.prisoner_count() < float(v) * g.fit_count(): return false
			"slaves_at_least":
				if g.slaves < int(v): return false
			"captive_room_at_least":
				if g.captive_room() < int(v): return false
			"skill_at_least":
				for s in v:
					if best_skill(s) < int(v[s]): return false
			"heroes_at_least":
				if g.heroes.size() < int(v): return false
			"renown_at_least":
				if player.renown < int(v): return false
			"prestige_at_least":
				if int(Reputation.prestige(player, g, _culture())["total"]) < int(v): return false
			"honor_at_least":
				if Reputation.honor(player, _culture()) < int(v): return false
			"honor_below":
				if Reputation.honor(player, _culture()) >= int(v): return false
			"pay_below":
				if g.pay_rate >= float(v): return false
			"in":
				if not _where(v): return false
			"flag":
				if not flags.has(v): return false
			"not_flag":
				if flags.has(v): return false
			"items_at_least":
				for id in v:
					if int(g.items.get(id, 0)) < int(v[id]): return false
	return true


## The people around: whose prestige and honor an event weighs and changes.
func _culture() -> String:
	return context.get("culture", "torc")


func _where(v) -> bool:
	var role: String = context.get("role", "")
	match v:
		"settlement":
			return role != ""
		"wild":
			return role == ""
	return role == v


func _fit_of_type(t: String) -> int:
	var n := 0
	for k in g.troops:
		if sim.units.unit(k)["type"] == t:
			n += g.fit(k)
	return n


func _fit_mounted() -> int:
	var n := 0
	for k in g.troops:
		if sim.units.unit(k)["mounted"]:
			n += g.fit(k)
	return n


func best_skill(s: String) -> int:
	var b := 0
	for h in g.heroes:
		b = maxi(b, h.skill(s))
	return b


# --- choices -------------------------------------------------------------------------

## The choices to show: hidden if their "if" fails, greyed out if their "needs" or cost fail.
func choices(e: Dictionary) -> Array:
	var out := []
	for i in e["choices"].size():
		var c: Dictionary = e["choices"][i]
		if not holds(c.get("if", {})):
			continue
		var ok := holds(c.get("needs", {})) and _can_pay(c.get("cost", {}))
		out.append({"index": i, "choice": c, "ok": ok, "hint": _hint(c)})
	return out


func _can_pay(cost: Dictionary) -> bool:
	return g.gold >= _gold_cost(cost) and g.slaves >= int(cost.get("slaves", 0)) and g.prisoner_count() >= int(cost.get("prisoners", 0))


func _gold_cost(cost: Dictionary) -> float:
	return float(cost.get("gold", 0)) + float(cost.get("gold_per_man", 0)) * g.fit_count()


func _hint(c: Dictionary) -> String:
	var parts := PackedStringArray()
	var cost: Dictionary = c.get("cost", {})
	if _gold_cost(cost) > 0.0:
		parts.append("%d silver" % _gold_cost(cost))
	if c.has("roll"):
		parts.append("%s roll, %d or more" % [CharacterRules.get_shared().skill_name(c["roll"]["skill"]), int(c["roll"]["dc"])])
	return ", ".join(parts)


## Takes a choice. Returns {"text", "roll" ({} if none), "summary" (what changed), "next" (an
## event to show now, or {}), "fight" (a spec, or {})}.
func choose(e: Dictionary, index: int) -> Dictionary:
	var c: Dictionary = e["choices"][index]
	var cost: Dictionary = c.get("cost", {})
	g.gold -= _gold_cost(cost)
	g.slaves -= int(cost.get("slaves", 0))
	if int(cost.get("prisoners", 0)) > 0:
		_lose_prisoners(int(cost["prisoners"]))
	var roll := {}
	var outcome: Dictionary = c.get("outcome", {})
	if c.has("roll"):
		roll = _roll(c["roll"])
		outcome = c["success"] if roll["ok"] else c["failure"]
	var summary := apply(outcome.get("effects", {}))
	for f in _list(outcome.get("flag", [])):
		flags[f] = true
	for f in _list(outcome.get("unflag", [])):
		flags.erase(f)
	var res := {"text": outcome.get("text", ""), "roll": roll, "summary": summary, "next": {}, "fight": {}}
	if outcome.has("next"):
		var days := int(outcome.get("next_in_days", 0))
		if days <= 0:
			res["next"] = by_id(outcome["next"])
		else:
			queued.append({"id": outcome["next"], "day": today() + days})
	if outcome.has("fight"):
		res["fight"] = outcome["fight"]
	return res


func _list(v) -> Array:
	return v if v is Array else [v]


func _roll(spec: Dictionary) -> Dictionary:
	var best := 0.0
	for h in g.heroes:
		best = maxf(best, float(h.skill(spec["skill"])) + float(h.attribute(spec.get("attr", "intelligence"))) / 4.0)
	var d := rng.randi_range(1, 20)
	var mod := int(floor(best))
	var ok := d == 20 or (d != 1 and d + mod >= int(spec["dc"]))
	return {"die": d, "mod": mod, "total": d + mod, "dc": int(spec["dc"]), "ok": ok,
		"skill": CharacterRules.get_shared().skill_name(spec["skill"])}


# --- effects -------------------------------------------------------------------------

## Applies effects; returns a plain account of what changed.
func apply(fx: Dictionary) -> String:
	var out := PackedStringArray()
	for k in fx:
		var v = fx[k]
		match k:
			"gold":
				var x := _amount(v)
				g.gold += x
				out.append("%+d silver" % x)
			"morale":
				var x := _amount(v)
				g.morale = clampf(g.morale + x, 0.0, 100.0)
				out.append("morale %+d" % x)
			"food":
				for good in v:
					var x := _amount(v[good])
					var gi: int = sim.db.index[good]
					g.cargo[gi] = maxf(0.0, g.cargo[gi] + x)
					out.append("%+d %s" % [x, sim.db.goods[gi]["name"]])
			"recruits":
				var n := int(_amount(v["n"]))
				sim.units.raise_into(g, rng, context.get("culture", "torc"), v.get("template", "peasants"), n)
				out.append("%d men join you" % n)
			"lose_men":
				var n := mini(int(_amount(v)), g.fit_count())
				var dead: int = Battle._kill(g, sim.units, n, rng, 0.0)[0]
				out.append("%d men lost" % dead)
			"wound":
				var n := int(_amount(v)) if not (v is Dictionary) else int(round(g.fit_count() * float(v["share"])))
				var hurt: int = Battle._kill(g, sim.units, n, rng, 1.0)[1]
				out.append("%d men hurt" % hurt)
			"prisoners":
				var x := int(_amount(v))
				if x > 0:
					x = mini(x, g.captive_room())
					var pk := UnitDB.make_key(context.get("culture", "torc"), "fighter", false, false, "novice")
					g.prisoners[pk] = int(g.prisoners.get(pk, 0)) + x
					out.append("%d prisoners" % x)
				elif x < 0:
					out.append("%d prisoners gone" % _lose_prisoners(-x))
			"slaves":
				var x := int(_amount(v))
				x = mini(x, g.captive_room()) if x > 0 else maxi(x, -g.slaves)
				g.slaves += x
				out.append("%+d slaves" % x)
			"items":
				for id in v:
					var x := int(_amount(v[id]))
					g.add_item(id, x)
					out.append("%+d %s" % [x, sim.units.item_name(id)])
			"xp":
				player.add_xp(int(_amount(v)))
				out.append("+%d experience" % int(_amount(v)))
			"renown":
				player.renown = maxi(0, player.renown + int(_amount(v)))
				out.append("renown %+d" % int(_amount(v)))
			"prestige", "honor":
				# a number for the local people, or {culture: number}
				var by: Dictionary = v if v is Dictionary else {_culture(): v}
				for c in by:
					var x := int(_amount(by[c]))
					if k == "prestige":
						Reputation.add_prestige(player, c, x)
					else:
						Reputation.add_honor(player, c, x)
					out.append("%s %+d with the %s" % [k, x, sim.units.rules["cultures"].get(c, {}).get("adjective", c)])
			"relation":
				# {"companions": n}: with every other character in the band
				for h in g.heroes:
					if h != player:
						Reputation.add_relation(player, h.id, int(_amount(v.get("companions", 0))))
				out.append("relations with your companions %+d" % int(_amount(v.get("companions", 0))))
			"heal":
				var n := int(_amount(v))
				var healed := 0
				for key in g.wounded.keys():
					var m := mini(n - healed, int(g.wounded[key]))
					g.wounded[key] = int(g.wounded[key]) - m
					if int(g.wounded[key]) <= 0:
						g.wounded.erase(key)
					healed += m
				out.append("%d wounded back on their feet" % healed)
			"slow_days":
				g.slow_days = maxi(g.slow_days, int(v) + 1)
				out.append("a slow march")
	return ", ".join(out)


func _amount(v) -> float:
	if v is Array:
		return float(rng.randi_range(int(v[0]), int(v[1])))
	return float(v)


func _lose_prisoners(n: int) -> int:
	var lost := 0
	for k in g.prisoners.keys():
		var m := mini(n - lost, int(g.prisoners[k]))
		g.prisoners[k] = int(g.prisoners[k]) - m
		if int(g.prisoners[k]) <= 0:
			g.prisoners.erase(k)
		lost += m
	return lost


## A fight an event starts: the enemy band, raised from the spec.
func make_enemy(spec: Dictionary) -> Group:
	var e := Group.new()
	e.name = spec.get("name", "Raiders")
	e.kind = "band"
	e.cargo = sim.db.zeros()
	e.basis = sim.db.zeros()
	e.gold = _amount(spec.get("gold", [10, 60]))
	e.pos = g.pos
	sim.units.raise_into(e, rng, spec.get("culture", context.get("culture", "torc")), spec.get("template", "militia"), int(_amount(spec.get("n", [6, 12]))))
	return e

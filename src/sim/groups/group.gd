class_name Group
extends RefCounted
## Anything that moves on the map: a caravan, a lord's warband, bandits, the player.
##
## A group belongs to a faction (a people) and, if it has one, a clan. It is "landed" when
## that clan holds towns or castles; merchant houses, mercenaries and bandits are landless.
## It carries named heroes, soldiers (unit key -> count, see UnitDB), each stack of soldiers
## with its own equipment (gear), the group's spare inventory (items) and trade goods (one
## float per good, see EconomyDB). A stack uses the best of what it holds, one piece per man
## and slot; anything more goes back to the inventory.

const DEFAULT_SPEED := 20.0 # map units per day on open grassland
const BOAT_SPEED := 28.0 # map units per day on open water
const DEFAULT_CAPACITY := 300.0 # weight units a caravan's wagons and mules carry

var id := 0
var name := ""
var kind := "party" # caravan, party, warband, bandits
var faction := ""
var clan := ""
var landed := false
var home := 0 # settlement id
var heroes: Array[Hero] = []
var troops := {} # unit key -> count
var troop_xp := {} # unit key -> experience banked by that stack towards promotions
var wounded := {} # unit key -> how many of that stack are wounded (counted in troops, don't fight)
var prisoners := {} # unit key -> count: enemies taken captive
var morale := 50.0 # 0-100, see Upkeep
var morale_target := 50.0
var morale_why := {} # what sets the target: reason -> points
var morale_memory := 0.0 # recent battles, fading
var pay_rate := 1.0 # wages are multiplied by this (Upkeep pay levels)
var slaves: Array[Dictionary] = [] # unnamed slaves held: {female, age, culture} (Slaves); they share the prisoners' space
var slow_days := 0
var people := 0 # refugees and settlers: the people on the move (their men are the troops)
var journey := {} # refugees and settlers: {kind, to (slot, refugees), at (Vector2, settlers), from, ref, culture, clan}
var lair := Vector2.INF # bandits: where they hide
var household: Array[Hero] = [] # characters here who neither lead nor fight: family, owned people, passengers
var victories := 0 # battles won in a row
var levied := 0 # a settlement's garrison: levy men raised into it for a fight (Population)
var gear := {} # unit key -> {item id: count}: what that stack holds and uses
var items := {} # item id -> count: the spare inventory
var cargo := PackedFloat32Array()
var basis := PackedFloat32Array() # average price paid per unit of cargo
var gold := 0.0
var capacity := DEFAULT_CAPACITY # weight units
var speed := DEFAULT_SPEED
var naval := false # boats: seas, lakes and navigable rivers only

# movement
var pos := Vector2.ZERO
var path := PackedVector2Array()
var modes := PackedByteArray() # how each remaining segment is travelled (WorldData.MODE_*)
var mode := 0 # how we're moving right now
var at := -1 # market slot we're in, or -1 on the road
var target := -1 # market slot we're heading to
var plan := {} # what the AI meant to do there
var wait := 0.0 # hours before it sets off

# history, for the AI and for reports
var visited: Array[int] = []
var trips := 0
var profit := 0.0
var sent_home := 0.0


func leader() -> Hero:
	return heroes[0] if not heroes.is_empty() else null


## A party skill is as good as the best hero in the party at it; a leader skill is the
## leader's own (CharacterRules scopes). Personal skills don't make a party better.
func party_skill(s: String) -> int:
	var r := CharacterRules.get_shared()
	match r.skill_scope(s):
		"leader":
			return leader().skill(s) if leader() != null else 0
		"party":
			var best := 0
			for h in heroes:
				best = maxi(best, h.skill(s))
			return best
	return 0


## Speed and carrying capacity from the party's skills and soldiers: call after heroes or
## troops join or leave. A group marches at the pace of its slowest soldiers.
func apply_skills(base_speed: float, base_capacity: float, units: UnitDB = null) -> void:
	speed = base_speed * (1.0 + 0.03 * party_skill("wayfinding")) * (troop_speed(units) if units != null else 1.0)
	capacity = base_capacity * (1.0 + 0.06 * party_skill("logistics"))


func troop_speed(units: UnitDB) -> float:
	var f := INF
	for k in troops:
		if int(troops[k]) > 0:
			f = minf(f, units.speed_factor(k))
	return 1.0 if f == INF else f


## How many men the band may lead (upkeep.json "army_size"): its leader's limit, raised by
## every kind of food carried, by better pay and by a string of victories.
func size_limit(db: EconomyDB = null) -> int:
	var base := leader().party_limit() if leader() != null else 10
	var r: Dictionary = Upkeep.rules()["army_size"]
	var kinds := 0
	if db != null:
		for gi in cargo.size():
			if Upkeep.is_food(db, gi) and cargo[gi] >= float(r["food_kind_at_least"]):
				kinds += 1
	var k := (1.0 + float(r["per_food_kind"]) * kinds) \
		* pow(clampf(pay_rate, 0.25, 4.0), float(r["pay_exponent"])) \
		* (1.0 + float(r["per_victory"]) * mini(victories, int(r["max_victories"])))
	return int(base * k)


func troop_count() -> int:
	var n := 0
	for u in troops:
		n += int(troops[u])
	return n


func add_troops(key: String, n: int) -> void:
	troops[key] = int(troops.get(key, 0)) + n
	if int(troops[key]) <= 0:
		troops.erase(key)
		troop_xp.erase(key)
		wounded.erase(key)
	elif int(wounded.get(key, 0)) > int(troops[key]):
		wounded[key] = troops[key]


## Men of a stack who can fight.
func fit(key: String) -> int:
	return int(troops.get(key, 0)) - int(wounded.get(key, 0))


func fit_count() -> int:
	var n := 0
	for k in troops:
		n += fit(k)
	return n


func prisoner_count() -> int:
	var n := 0
	for k in prisoners:
		n += int(prisoners[k])
	return n


## Room left for captives: prisoners and slaves share it.
## The household's owned people travelling with their owner (they share the captives' room).
func owned_here() -> int:
	var n := 0
	for h in household:
		if h.owner != 0:
			n += 1
	return n


func captive_room() -> int:
	return prisoner_limit() - prisoner_count() - slaves.size() - owned_here()


## How many prisoners the band can keep: a base, more with the leader's Prisoner Keeping.
func prisoner_limit() -> int:
	var r: Dictionary = Battle.rules()["prisoners"]
	return int(r["base_limit"]) + int(r["per_level"]) * party_skill("prisoners")


func wounded_count() -> int:
	var n := 0
	for k in wounded:
		n += int(wounded[k])
	return n


## `n` fit men of a stack are wounded: they stay, with their equipment, but don't fight.
func wound(key: String, n: int) -> void:
	n = mini(n, fit(key))
	if n > 0:
		wounded[key] = int(wounded.get(key, 0)) + n


## A day of healing: `share` of the wounded get up (fractions by chance). A rider who heals
## may come back without his horse, or with a horse a quality worse (rules in battle.json).
## Returns how many healed.
func heal(units: UnitDB, rng: RandomNumberGenerator, share: float, lose_horse: float, worse_horse: float) -> int:
	var healed := 0
	for k in wounded.keys():
		var w := int(wounded.get(k, 0))
		if w <= 0:
			continue
		var want := w * share
		var n := mini(w, int(want) + (1 if rng.randf() < want - floorf(want) else 0))
		for i in n:
			if not troops.has(k):
				break
			wounded[k] = int(wounded[k]) - 1
			if int(wounded[k]) <= 0:
				wounded.erase(k)
			healed += 1
			if not units.unit(k)["mounted"]:
				continue
			var r := rng.randf()
			if r < lose_horse:
				# his horse died: he comes back on foot
				var before := items.duplicate()
				_move_men(units, k, units.with_horse(k, false), 1)
				for id in items.keys():
					if UnitDB.is_horse(id) and int(items[id]) > int(before.get(id, 0)):
						add_item(id, -1) # the horse he rode out on, freed by the move, is dead
						break
			elif r < lose_horse + worse_horse:
				var h := _horse_of(units, k, true)
				if h != "" and UnitDB.worse_horse(h) != h:
					gear[k][h] = int(gear[k][h]) - 1
					if int(gear[k][h]) <= 0:
						gear[k].erase(h)
					gear[k][UnitDB.worse_horse(h)] = int(gear[k].get(UnitDB.worse_horse(h), 0)) + 1
	return healed


## Up to `n` wounded men back on their feet at once (no horse lost). Returns how many.
func get_up(n: int) -> int:
	var up := 0
	for k in wounded.keys():
		var m := mini(n - up, int(wounded[k]))
		wounded[k] = int(wounded[k]) - m
		if int(wounded[k]) <= 0:
			wounded.erase(k)
		up += m
	return up


## Up to `n` prisoners gone (freed, escaped, hanged). Returns how many.
func release_prisoners(n: int) -> int:
	var gone := 0
	for k in prisoners.keys():
		var m := mini(n - gone, int(prisoners[k]))
		prisoners[k] = int(prisoners[k]) - m
		if int(prisoners[k]) <= 0:
			prisoners.erase(k)
		gone += m
	return gone


## The best (or worst) horse a stack holds, or "".
func _horse_of(units: UnitDB, key: String, best: bool) -> String:
	var pick := ""
	for id in gear.get(key, {}):
		if UnitDB.is_horse(id) and (pick == "" or (units.item_power(id) > units.item_power(pick)) == best):
			pick = id
	return pick


func add_item(id: String, n: int) -> void:
	items[id] = int(items.get(id, 0)) + n
	if int(items[id]) <= 0:
		items.erase(id)


## Adds `n` men of a kind, bringing `kit` (item -> count per man) with them.
func add_men(units: UnitDB, key: String, n: int, kit := {}) -> void:
	add_troops(key, n)
	if not gear.has(key):
		gear[key] = {}
	for id in kit:
		gear[key][id] = int(gear[key].get(id, 0)) + int(kit[id]) * n
	_trim(units, key)


## Gives `n` of an inventory item to one stack. The stack keeps the best it has, one per man
## and slot; what it no longer needs goes back to the inventory. Only items the stack can use
## (its type's weapons, armour, shields if shielded, horses if mounted) are given. Returns how
## many were handed over.
func give(units: UnitDB, key: String, id: String, n: int) -> int:
	if not troops.has(key) or units.slot_for(key, id) == "":
		return 0
	n = mini(n, int(items.get(id, 0)))
	if n <= 0:
		return 0
	add_item(id, -n)
	if not gear.has(key):
		gear[key] = {}
	gear[key][id] = int(gear[key].get(id, 0)) + n
	_trim(units, key)
	return n


## Men who fall: they leave, their equipment stays with the group's inventory.
func remove_men(units: UnitDB, key: String, n: int) -> void:
	add_troops(key, -mini(n, fit(key)))
	_trim(units, key)


## What a stack uses, by slot: {"weapon": {item: n}, "armour": {...}, "shield": {...}, "mount": {...}}.
func stack_use(units: UnitDB, key: String) -> Dictionary:
	var out := {"weapon": {}, "armour": {}, "shield": {}, "mount": {}}
	for id in gear.get(key, {}):
		var slot := units.slot_for(key, id)
		if slot != "":
			out[slot][id] = int(gear[key][id])
	return out


## Keeps, for each slot, the best pieces up to one per man; returns the rest to the inventory.
func _trim(units: UnitDB, key: String) -> void:
	var have: Dictionary = gear.get(key, {})
	var n := int(troops.get(key, 0))
	var keep := {}
	for slot in ["weapon", "armour", "shield", "mount"]:
		var ids := have.keys().filter(func(id: String) -> bool: return units.slot_for(key, id) == slot)
		ids.sort_custom(func(a: String, b: String) -> bool: return units.item_power(a) > units.item_power(b))
		var room := n
		for id in ids:
			var k := mini(room, int(have[id]))
			if k > 0:
				keep[id] = k
			room -= k
	for id in have:
		var extra := int(have[id]) - int(keep.get(id, 0))
		if extra > 0:
			add_item(id, extra)
	if n <= 0:
		gear.erase(key)
	else:
		gear[key] = keep


## Moves `m` men from one stack to another; they take the best pieces of their stack's
## equipment with them, one per slot.
func _move_men(units: UnitDB, from: String, to: String, m: int) -> void:
	m = mini(m, fit(from))
	if m <= 0:
		return
	var have: Dictionary = gear.get(from, {})
	var carried := {}
	for slot in ["weapon", "armour", "shield", "mount"]:
		var ids := have.keys().filter(func(id: String) -> bool: return units.slot_for(from, id) == slot)
		ids.sort_custom(func(a: String, b: String) -> bool: return units.item_power(a) > units.item_power(b))
		var room := m
		for id in ids:
			var k := mini(room, int(have[id]))
			if k > 0:
				carried[id] = int(carried.get(id, 0)) + k
				have[id] = int(have[id]) - k
				room -= k
	for id in have.keys():
		if int(have[id]) <= 0:
			have.erase(id)
	add_troops(from, -m)
	add_troops(to, m)
	if not gear.has(to):
		gear[to] = {}
	for id in carried:
		gear[to][id] = int(gear[to].get(id, 0)) + int(carried[id])
	_trim(units, from)
	_trim(units, to)


## Puts `n` men of a stack on horses from the inventory (or, n < 0, takes them off; the horses
## go back to the inventory). Returns how many changed.
func give_horses(units: UnitDB, key: String, n: int) -> int:
	var best := ""
	for id in items:
		if UnitDB.is_horse(id) and (best == "" or units.item_power(id) > units.item_power(best)):
			best = id
	return _variant(units, key, n, "mounted", best)


## Gives `n` men of a stack shields from the inventory (or, n < 0, takes them away).
func give_shields(units: UnitDB, key: String, n: int) -> int:
	return _variant(units, key, n, "shield", units.shield())


func _variant(units: UnitDB, key: String, n: int, flag: String, item_id: String) -> int:
	var u := units.unit(key)
	if u.is_empty() or n == 0 or u[flag] == (n > 0):
		return 0
	var other := units.with_horse(key, n > 0) if flag == "mounted" else units.with_shield(key, n > 0)
	if n > 0:
		n = mini(n, mini(int(items.get(item_id, 0)), fit(key)))
		if n <= 0:
			return 0
		_move_men(units, key, other, n)
		give(units, other, item_id, n)
		return n
	n = mini(-n, int(troops.get(key, 0)))
	_move_men(units, key, other, n) # the horses or shields they carried go back to the inventory
	return n


## Hands everything out again: all the equipment of all stacks and the inventory is pooled,
## then each stack takes the best it can use, higher ranks first. Horses and shields stay
## with whoever has them.
func equip_all(units: UnitDB) -> void:
	for k in gear:
		for id in gear[k]:
			if not UnitDB.is_horse(id) and id != units.shield():
				add_item(id, int(gear[k][id]))
		var kept := {}
		for id in gear[k]:
			if UnitDB.is_horse(id) or id == units.shield():
				kept[id] = gear[k][id]
		gear[k] = kept
	var keys := troops.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return units.unit(a)["rank"] > units.unit(b)["rank"])
	for k in keys:
		var ids := items.keys().filter(func(id: String) -> bool: return units.slot_for(k, id) in ["weapon", "armour"])
		ids.sort_custom(func(a: String, b: String) -> bool: return units.item_power(a) > units.item_power(b))
		var need := {"weapon": int(troops[k]), "armour": int(troops[k])}
		for id in ids:
			var slot := units.slot_for(k, id)
			var g := mini(int(need[slot]), int(items.get(id, 0)))
			if g > 0:
				give(units, k, id, g)
				need[slot] -= g


## Gives every soldier `per_man` experience; stacks promote men as their banked experience
## covers the step to the next level. Returns how many men were promoted.
func train(per_man: float, units: UnitDB) -> int:
	var promoted := 0
	for k in troops.keys():
		var u := units.unit(k)
		if u.is_empty():
			continue
		var n := fit(k)
		var step := units.xp_to_next(u["rank"])
		if n <= 0 or step == INF:
			continue
		var bank := float(troop_xp.get(k, 0.0)) + per_man * n
		var up := mini(n, int(bank / step))
		bank -= up * step
		troop_xp[k] = bank
		if up > 0:
			_move_men(units, k, units.promoted(k), up) # rank only: they keep their equipment
			promoted += up
	return promoted


func wages(units: UnitDB) -> float:
	var w := 0.0
	for u in troops:
		w += units.wage(u) * int(troops[u])
	return w * pay_rate


## Fighting strength with the equipment the men use (men without a weapon or armour fight
## without).
func strength(units: UnitDB) -> float:
	var s := 0.0
	for k in troops:
		s += stack_strength(units, k)
	return s + heroes.size() * float(Battle.rules()["close"]["hero_power"])


func stack_strength(units: UnitDB, key: String) -> float:
	var n := fit(key) # the wounded don't fight; the best equipment goes to those who do
	var use := stack_use(units, key)
	var w := _runs(units, use["weapon"], n)
	var a := _runs(units, use["armour"], n)
	# walk both lists of [item, men] together, best first
	var s := 0.0
	var i := 0
	var j := 0
	var wi := 0 # men of w[i] already counted
	var aj := 0
	while i < w.size() and j < a.size():
		var m := mini(int(w[i][1]) - wi, int(a[j][1]) - aj)
		s += m * units.strength(key, w[i][0], a[j][0])
		wi += m
		aj += m
		if wi >= int(w[i][1]):
			i += 1
			wi = 0
		if aj >= int(a[j][1]):
			j += 1
			aj = 0
	return s


## [[item, men], ...] best first, up to `n` men, the rest with nothing ("").
func _runs(units: UnitDB, have: Dictionary, n: int) -> Array:
	var ids := have.keys()
	ids.sort_custom(func(x: String, y: String) -> bool: return units.item_power(x) > units.item_power(y))
	var out := []
	var left := n
	for id in ids:
		var m := mini(left, int(have[id]))
		if m > 0:
			out.append([id, m])
			left -= m
	if left > 0:
		out.append(["", left])
	return out


## Soldiers by name, biggest first: "12 novice Torc spearmen, 3 ...".
func describe_troops(units: UnitDB, most := 4) -> String:
	var by_name := {}
	for k in troops:
		var nm := units.name(k)
		by_name[nm] = int(by_name.get(nm, 0)) + int(troops[k])
	var names := by_name.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return by_name[a] > by_name[b])
	var plural := {}
	for k in troops:
		plural[units.name(k)] = units.name(k, true)
	var parts := PackedStringArray()
	for i in mini(most, names.size()):
		var n: int = by_name[names[i]]
		parts.append("%d %s" % [n, plural[names[i]] if n > 1 else names[i]])
	if names.size() > most:
		var rest := 0
		for i in range(most, names.size()):
			rest += int(by_name[names[i]])
		parts.append("%d others" % rest)
	return ", ".join(parts)


func cargo_weight(db: EconomyDB) -> float:
	var w := 0.0
	for g in cargo.size():
		w += cargo[g] * db.weight[g]
	return w


func is_moving() -> bool:
	return not path.is_empty()


## Follows a route from WorldData.find_route (its first point is where we stand).
func set_route(r: Dictionary) -> void:
	path = (r["points"] as PackedVector2Array).duplicate()
	modes = (r["modes"] as PackedByteArray).duplicate()
	if not path.is_empty():
		path.remove_at(0)


## Moves along the path. Speed depends on how each segment is travelled: terrain off-road,
## the road itself on roads, the water for boats. Returns true on arrival.
func advance(hours: float, world: WorldData) -> bool:
	if path.is_empty():
		return false
	var base := speed * world.cell_px / 24.0 # px per hour at cost 1
	while hours > 0.0 and not path.is_empty():
		mode = modes[0] if not modes.is_empty() else WorldData.MODE_LAND
		var next := path[0]
		var v := base / world.mode_cost(mode, pos)
		var d := pos.distance_to(next)
		if d <= v * hours:
			pos = next
			hours -= d / v
			path.remove_at(0)
			if not modes.is_empty():
				modes.remove_at(0)
		else:
			pos += (next - pos) / d * v * hours
			hours = 0.0
	return path.is_empty()


## Best-known goods first, for tooltips.
func top_cargo(db: EconomyDB, n: int) -> Array:
	var list := []
	for g in cargo.size():
		if cargo[g] >= 1.0:
			list.append([cargo[g] * db.base_price[g], g])
	list.sort_custom(func(a, b): return a[0] > b[0])
	var out := []
	for i in mini(n, list.size()):
		out.append([list[i][1], cargo[list[i][1]]])
	return out

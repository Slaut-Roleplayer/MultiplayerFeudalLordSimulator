class_name Group
extends RefCounted
## Anything that moves on the map: a caravan, a lord's warband, bandits, the player.
##
## A group belongs to a faction (a people) and, if it has one, a clan. It is "landed" when
## that clan holds towns or castles; merchant houses, mercenaries and bandits are landless.
## It carries named heroes, soldiers (unit key "type/rank" -> count, see UnitDB), its
## equipment (item id -> count: weapons, armour, horses) and trade goods (one float per
## good, see EconomyDB). Soldiers use the best of the equipment that suits their type; the
## rest is the group's spare inventory (equipment()).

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
var items := {} # item id -> count: all the group's equipment, in use or spare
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


## How many men the party may count: the leader's limit, plus the other heroes.
func size_limit() -> int:
	return (leader().party_limit() if leader() != null else 10)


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


func add_item(id: String, n: int) -> void:
	items[id] = int(items.get(id, 0)) + n
	if int(items[id]) <= 0:
		items.erase(id)


## Who uses what. Each type takes the best weapons of its kind, one per man, and everyone
## the best armour, one per man; higher ranks are served first. Mounted men ride the horses
## they were given. Returns {"use": {unit key: {"weapons": {item: n}, "armour": {item: n}}},
## "spare": {item: n}} — what is left over stays in the inventory.
func equipment(units: UnitDB) -> Dictionary:
	var spare := items.duplicate()
	var use := {}
	var keys := troops.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return units.unit(a)["rank"] > units.unit(b)["rank"])
	for k in keys:
		use[k] = {"weapons": {}, "armour": {}}
	var mounted := 0
	for k in keys:
		if units.unit(k)["mounted"]:
			mounted += int(troops[k])
	if mounted > 0:
		spare[units.horse()] = int(spare.get(units.horse(), 0)) - mounted
		if int(spare[units.horse()]) <= 0:
			spare.erase(units.horse())
	for kind in UnitDB.WEAPONS:
		_hand_out(units, spare, keys.filter(func(k: String) -> bool: return units.weapon_kind(k) == kind),
			[kind], use, "weapons")
	_hand_out(units, spare, keys, UnitDB.ARMOUR, use, "armour")
	return {"use": use, "spare": spare}


func _hand_out(units: UnitDB, spare: Dictionary, keys: Array, kinds: Array, use: Dictionary, slot: String) -> void:
	var pool := spare.keys().filter(func(id: String) -> bool: return units.item_kind(id) in kinds)
	pool.sort_custom(func(a: String, b: String) -> bool: return units.item_power(a) > units.item_power(b))
	var i := 0
	for k in keys:
		var need := int(troops[k])
		while need > 0 and i < pool.size():
			var id: String = pool[i]
			var take := mini(need, int(spare[id]))
			use[k][slot][id] = int(use[k][slot].get(id, 0)) + take
			spare[id] = int(spare[id]) - take
			need -= take
			if int(spare[id]) <= 0:
				spare.erase(id)
				i += 1


## Puts `n` men of a stack on spare horses (or takes them off, n < 0, the horses going back
## to the inventory). Returns how many moved.
func give_horses(units: UnitDB, key: String, n: int) -> int:
	var u := units.unit(key)
	if u.is_empty():
		return 0
	if n > 0:
		var free := int(equipment(units)["spare"].get(units.horse(), 0))
		n = mini(n, mini(free, int(troops.get(key, 0)))) if not u["mounted"] else 0
		if n > 0:
			add_troops(key, -n)
			add_troops(units.with_horse(key, true), n)
		return n
	n = mini(-n, int(troops.get(key, 0))) if u["mounted"] else 0
	if n > 0:
		add_troops(key, -n)
		add_troops(units.with_horse(key, false), n)
	return n


## Gives every soldier `per_man` experience; stacks promote men as their banked experience
## covers the step to the next level. Returns how many men were promoted.
func train(per_man: float, units: UnitDB) -> int:
	var promoted := 0
	for k in troops.keys():
		var u := units.unit(k)
		if u.is_empty():
			continue
		var n := int(troops.get(k, 0))
		var step := units.xp_to_next(u["rank"])
		if n <= 0 or step == INF:
			continue
		var bank := float(troop_xp.get(k, 0.0)) + per_man * n
		var up := mini(n, int(bank / step))
		bank -= up * step
		troop_xp[k] = bank
		if up > 0:
			var nk := units.promoted(k) # rank only: equipment stays with the group
			add_troops(k, -up)
			add_troops(nk, up)
			promoted += up
	return promoted


func wages(units: UnitDB) -> float:
	var w := 0.0
	for u in troops:
		w += units.wage(u) * int(troops[u])
	return w


## Fighting strength with the equipment the men actually use (men left without a weapon or
## armour fight without).
func strength(units: UnitDB) -> float:
	var eq: Dictionary = equipment(units)["use"]
	var s := 0.0
	for k in troops:
		s += stack_strength(units, k, eq[k])
	return s + heroes.size() * 20.0


## A stack's strength given what it uses: {"weapons": {item: n}, "armour": {item: n}}.
func stack_strength(units: UnitDB, key: String, use: Dictionary) -> float:
	var n := int(troops[key])
	var w: Array = _per_man(use["weapons"], n)
	var a: Array = _per_man(use["armour"], n)
	var s := 0.0
	for i in n:
		s += units.strength(key, w[i], a[i])
	return s


func _per_man(have: Dictionary, n: int) -> Array:
	var out := []
	for id in have:
		for j in int(have[id]):
			out.append(id)
	while out.size() < n:
		out.append("")
	return out


## Soldiers by name, biggest first: "12 novice spearmen, 3 ...".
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


func cargo_value(db: EconomyDB) -> float:
	var v := 0.0
	for g in cargo.size():
		v += cargo[g] * db.base_price[g]
	return v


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

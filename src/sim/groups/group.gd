class_name Group
extends RefCounted
## Anything that moves on the map: a caravan, a lord's warband, bandits, the player.
##
## A group belongs to a faction (a people) and, if it has one, a clan. It is "landed" when
## that clan holds towns or castles; merchant houses, mercenaries and bandits are landless.
## It carries named heroes, generic troops (unit key -> count, see UnitDB), equipment items
## (item id -> count) and trade goods (one float per good, see EconomyDB).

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
var items := {} # item id -> count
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


func add_all(mix: Dictionary) -> void:
	for k in mix:
		add_troops(k, int(mix[k]))


## Gives every soldier `per_man` experience; stacks promote men as their banked experience
## covers the step to the next level. Returns how many men were promoted.
func train(per_man: float, units: UnitDB) -> int:
	var promoted := 0
	for k in troops.keys():
		var u := units.unit(k)
		if u.is_empty():
			continue
		var n := int(troops.get(k, 0))
		var step := units.xp_to_next(u["level"])
		if n <= 0 or step == INF:
			continue
		var bank := float(troop_xp.get(k, 0.0)) + per_man * n
		var up := mini(n, int(bank / step))
		bank -= up * step
		troop_xp[k] = bank
		if up > 0:
			var nk := units.promoted(k)
			add_troops(k, -up)
			add_troops(nk, up)
			promoted += up
	return promoted


func wages(units: UnitDB) -> float:
	var w := 0.0
	for u in troops:
		w += units.wage(u) * int(troops[u])
	return w


func strength(units: UnitDB) -> float:
	var s := 0.0
	for u in troops:
		s += units.strength(u) * int(troops[u])
	return s + heroes.size() * 20.0


## Soldiers by name, biggest first: "12 novice Torc light spearmen, 3 ...". Stacks that
## differ only in gear count together.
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

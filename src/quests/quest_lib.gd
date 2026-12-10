class_name QuestLib
extends RefCounted
## What every quest can use: places at a distance, rewards and deadlines by distance, new
## characters, paying and judging (data/quests/quests.json).

const PATH := "res://data/quests/quests.json"

static var _rules := {}


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _rules


## The rules of one quest kind (quests.json, under its id).
static func of(kind: String) -> Dictionary:
	return rules().get(kind, {})


static func hex_px(sim: WorldSim) -> float:
	var w := sim.world
	return w.hex.centre(0).distance_to(w.hex.centre(w.hex.neighbours(0)[0]))


## Length of the road from a to b, in hexes (INF if there is no way).
static func hexes(sim: WorldSim, a: Vector2, b: Vector2) -> float:
	var pts: PackedVector2Array = sim.world.find_route(a, b)["points"]
	if pts.size() < 2:
		return INF
	var d := 0.0
	for i in pts.size() - 1:
		d += pts[i].distance_to(pts[i + 1])
	return d / hex_px(sim)


## A random settlement (not ruined, not `from`) between min and max hexes away by road,
## passing `keep` if given. null if none.
static func place_between(ctx: QuestContext, from: Market, min_hex: float, max_hex: float, keep := Callable()) -> Market:
	var step := hex_px(ctx.sim)
	var pool: Array[Market] = []
	for m in ctx.sim.markets:
		if m == from or m.ruined:
			continue
		var crow := m.pos.distance_to(from.pos) / step
		if crow < min_hex * 0.7 or crow > max_hex:
			continue
		if keep.is_valid() and not keep.call(m):
			continue
		pool.append(m)
	Gender.shuffle(pool, ctx.rng)
	for m in pool.slice(0, 6):
		var d := hexes(ctx.sim, from.pos, m.pos)
		if d >= min_hex and d <= max_hex:
			return m
	return null


## Silver for a journey of `hex_count` hexes.
static func reward_for(hex_count: float) -> float:
	var r := rules()
	return roundf(float(r["reward_base"]) + float(r["reward_per_hex"]) * hex_count)


## The game hour a journey of `hex_count` hexes must be done by: the time the band would take,
## times deadline_factor, plus deadline_extra_days.
static func deadline_for(ctx: QuestContext, hex_count: float) -> float:
	var r := rules()
	var days := hex_count * hex_px(ctx.sim) / maxf(1.0, ctx.band.speed)
	return ctx.hours() + 24.0 * (days * float(r["deadline_factor"]) + float(r["deadline_extra_days"]))


static func time_left(ctx: QuestContext, deadline: float) -> String:
	if deadline == INF:
		return "no hurry"
	var h := deadline - ctx.hours()
	if h <= 0.0:
		return "too late"
	return "%d days left" % ceili(h / 24.0) if h >= 24.0 else "%d hours left" % ceili(h)


## Someone new: a character of a people, registered in the world, in a group (a
## settlement's: QuestLib.home(ctx, m)).
static func person(ctx: QuestContext, culture: String, female: bool, age: int, where: Group, role := "trader") -> Hero:
	var h := Hero.generate(ctx.rng, ctx.sim.units, ctx.sim._new_id(), culture, role)
	h.female = female
	h.name = ctx.sim.units.random_name(ctx.rng, culture, female)
	h.age = age
	ctx.sim.add_character(h)
	ctx.sim.place(h, where)
	return h


## The group of a settlement, where its people live.
static func home(ctx: QuestContext, m: Market) -> Group:
	return ctx.sim.settlement_group(m.id) if m != null else null


static func place_name(ctx: QuestContext, id: int) -> String:
	return ctx.sim.world.by_id[id]["name"]


## The player is paid, and the giver and his people think better of him.
static func pay(ctx: QuestContext, q: Quest, relation: int, trust: int) -> void:
	ctx.band.gold += q.reward
	_judge(ctx, q, relation, trust)


## The giver and his people think worse of the player.
static func blame(ctx: QuestContext, q: Quest, relation: int, trust: int) -> void:
	_judge(ctx, q, relation, trust)


static func _judge(ctx: QuestContext, q: Quest, relation: int, trust: int) -> void:
	if q.giver != null:
		Reputation.add_relation(ctx.player, q.giver.id, relation)
		Reputation.add_trustworthiness(ctx.player, q.giver.culture, trust)


## The player's band is within `hex_count` hexes of a point.
static func near(ctx: QuestContext, p: Vector2, hex_count: float) -> bool:
	return ctx.band.pos.distance_to(p) <= hex_count * hex_px(ctx.sim)


static func him(h: Hero) -> String:
	return "her" if h != null and h.female else "him"


static func his(h: Hero) -> String:
	return "her" if h != null and h.female else "his"


## A group on the map by id (null if it is no longer on the map).
static func group(ctx: QuestContext, id: int) -> Group:
	for g in ctx.sim.groups:
		if g.id == id:
			return g
	return null


## The settlement nearest a point (not ruined), for news of where someone is.
static func nearest_place(ctx: QuestContext, p: Vector2) -> Market:
	var best: Market = null
	for m in ctx.sim.markets:
		if not m.ruined and (best == null or m.pos.distance_squared_to(p) < best.pos.distance_squared_to(p)):
			best = m
	return best


## Removes up to `n` of the band's troops that `fits(unit dict)` accepts, fit men first;
## returns {unit key: count} of those removed.
static func take_men(ctx: QuestContext, n: int, fits: Callable) -> Dictionary:
	var out := {}
	for k in ctx.band.troops.keys():
		if n <= 0:
			break
		var u := ctx.sim.units.unit(k)
		if u.is_empty() or not fits.call(u):
			continue
		var m := mini(n, ctx.band.fit(k))
		if m > 0:
			ctx.band.remove_men(ctx.sim.units, k, m)
			out[k] = m
			n -= m
	return out


## How many of the band's fit troops `fits(unit dict)` accepts.
static func count_men(ctx: QuestContext, fits: Callable) -> int:
	var n := 0
	for k in ctx.band.troops:
		var u := ctx.sim.units.unit(k)
		if not u.is_empty() and fits.call(u):
			n += ctx.band.fit(k)
	return n


## What the place where quests are given is called among a people.
static func tavern_name(culture: String) -> String:
	var t: Dictionary = rules()["tavern_names"]
	return t.get(culture, t["_default"])

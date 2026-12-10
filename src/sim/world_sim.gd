class_name WorldSim
extends RefCounted
## The living world, without any drawing: markets, groups and the clock.
## The campaign map calls advance(hours); tests call it too, headless.
## Everything random uses this object's seeded RNG, so a host can run it for everyone.

const CARAVAN_GOLD := 2500.0
const CARAVAN_KEEP := 5000.0 # above this, half the surplus goes to the owners
const LOCAL_SHARE := 0.35 # share of a village's surplus that reaches its town each day
const INDEPENDENT_CARAVANS := 12
## Peddlers and local markets: between each market and its nearest neighbours, a little of
## a good flows from where it is plentiful to where it is short, when the price gap is wider
## than the cost of carrying it. Caravans live off the long-distance gaps this leaves.
const PEDDLER_NEIGHBOURS := 8
const PEDDLER_SHARE := 0.2
const PEDDLER_GAP := 1.35 # buyer's price must beat the seller's by this factor
## Regional supply: each town and castle also draws, through local dealers, on the nearest
## SUPPLY_SOURCES producers of every good it uses, within SUPPLY_RANGE map pixels.
const SUPPLY_SOURCES := 2
const SUPPLY_RANGE := 400.0
## Roads are built where people travel. Every ROAD_SEASON_DAYS, the busiest journeys not
## already served by a road get one, up to ROAD_BUDGET_PX of new road; traffic counts then
## halve, so old habits fade. Roads are planned to reuse existing roads and bridges.
const ROAD_SEASON_DAYS := 30
const ROAD_BUDGET_PX := 3500.0
const ROADS_PER_SEASON := 25
const ROAD_MIN_TRAFFIC := 3.0
const BRIDGE_COST := {2: 1.0, 3: 2.5, 4: 6.0} # extra planning cost: bridges are expensive
const ROAD_REUSE := 0.3 # planning cost factor of cells that already have a road
const BOAT_CAPACITY := 500.0

var world: WorldData
var db: EconomyDB
var units: UnitDB
var markets: Array[Market] = []
var slot_of := {} # settlement id -> market slot
var index := MarketIndex.new()
var groups: Array[Group] = []
var rng := RandomNumberGenerator.new()
var hours := 0.0
var day := 0
var clan_gold := {}
var unreachable := {} # Vector2i(from slot, to slot) -> true, for land caravans
var unreachable_by_boat := {}

# traffic, for roads
var od := {} # Vector2i(slot a, slot b), a < b -> how much people travel between them
var heat := PackedFloat32Array() # hours spent by land groups in each hex
var crossings := {} # river hex -> hours spent fording it
var _plan := AStar2D.new() # road planning: the land hexes, weighted by what a road costs to build
var roads_built := 0
var trip_ratio := [0.0, 0.0] # sum of actual / estimated trip time, count (wagons)
var trip_ratio_naval := [0.0, 0.0]
var _next_id := 1

# statistics
var traded := PackedFloat32Array() # units bought and sold by caravans, per good
var decisions := 0
var candidates_seen := 0
var bailouts := 0
var daily_ms := 0.0


func setup(p_world: WorldData, seed := 1500) -> void:
	world = p_world
	db = EconomyDB.load_default()
	units = UnitDB.load_default()
	units.horse_base_price = db.base_price[db.index["horses"]]
	units.cloth_base_price = db.base_price[db.index["cloth"]]
	rng.seed = seed
	traded = db.zeros()
	for s in world.settlements:
		var m := Market.new()
		m.setup(db, s, markets.size())
		slot_of[s["id"]] = m.slot
		markets.append(m)
	calibrate()
	for m in markets:
		m.harbour = world.harbours.has(m.id)
	index.setup(db, markets)
	index.build_near_harbour()
	_build_pairs()
	_build_peddler_pairs()
	heat.resize(world.hex.count())
	heat.fill(0.0)
	_setup_road_planning()
	_mark_roads()
	Gender.assign_laws(world, rng) # clans' laws decide who they raise as soldiers
	_spawn_caravans()
	_spawn_ships()
	_spawn_garrisons()
	Population.set_references(self)
	Lords.setup(self)
	WarbandAI.spawn_bandits(self)


# --- Calibration ------------------------------------------------------------

## Supply over demand that calibration aims for, by kind of good.
const TARGET := {"food": 1.1, "drink": 1.15, "material": 1.25, "craft": 1.2, "animal": 1.1, "luxury": 0.95, "labour": 1.0}

## Scales total production and workshop capacity so that, over the whole map, each good
## is made at about TARGET times what is used. Where things are made doesn't change, only
## how much: the world's geography decides who trades with whom, this keeps the totals sane
## whatever world the map was imported from. Results are kept in `calibration` for reports.
var calibration := {}


func calibrate() -> void:
	# 1. Workshops: capacity per output good against what people consume of it.
	var consumed := db.zeros()
	var capacity := db.zeros()
	for m in markets:
		for g in db.count():
			consumed[g] += m.consume[g]
		for w in m.workshops:
			var r: Dictionary = db.recipes[w["recipe"]]
			capacity[r["output"]] += w["capacity"] * float(r["variants"][0]["yield"])
	var made := db.zeros()
	for m in markets:
		for g in db.count():
			made[g] += m.produce[g]
	for g in db.count():
		if capacity[g] <= 0.0:
			continue
		var want: float = TARGET[db.goods[g]["cat"]] * consumed[g] - made[g]
		var k := clampf(want / capacity[g], 0.25, 8.0)
		calibration["workshop " + db.goods[g]["id"]] = k
		for m in markets:
			for w in m.workshops:
				if db.recipes[w["recipe"]]["output"] == g:
					w["capacity"] *= k
	# 2. Raw production against consumption plus what workshops now need.
	var demand := consumed.duplicate()
	for m in markets:
		for w in m.workshops:
			var r: Dictionary = db.recipes[w["recipe"]]
			for inp in r["variants"][0]["inputs"]:
				demand[inp[0]] += inp[1] * w["capacity"]
	for g in db.count():
		if made[g] <= 0.0 or demand[g] <= 0.0:
			continue
		var lo := 0.8 if db.is_food[g] == 1 else 0.2
		var hi := 1.5 if db.is_food[g] == 1 else 8.0
		var k := clampf(TARGET[db.goods[g]["cat"]] * demand[g] / made[g], lo, hi)
		calibration["production " + db.goods[g]["id"]] = k
		for m in markets:
			m.produce[g] *= k
	for m in markets:
		m.recompute()
		for g in db.count():
			m.stock[g] = m.desired[g] * 0.8 + m.produce[g] * 6.0
			if db.goods[g]["cat"] == "labour" and m.produce[g] <= 0.0:
				m.stock[g] = 0.0 # only what is sold there


# --- Groups -------------------------------------------------------------------

func _spawn_caravans() -> void:
	var landed := {}
	for m in markets:
		if m.role != "village":
			landed[m.settlement["clan"]] = true
	var towns: Array[Market] = []
	for m in markets:
		if m.role == "town":
			towns.append(m)
	for m in towns:
		var n := 1 + (1 if m.pop_k >= 60.0 else 0)
		for i in n:
			var clan: String = m.settlement["clan"]
			groups.append(_make_caravan(m, clan, landed.has(clan)))
	# Merchant houses with no land of their own.
	for i in INDEPENDENT_CARAVANS:
		var m := towns[rng.randi_range(0, towns.size() - 1)]
		var g := _make_caravan(m, "", false)
		g.name = "%s, free trader" % g.leader().name
		groups.append(g)


func _make_caravan(home: Market, clan: String, landed: bool) -> Group:
	var c := Group.new()
	c.id = _new_id()
	c.kind = "caravan"
	c.faction = home.culture
	c.clan = clan
	c.landed = landed
	c.home = home.id
	var boss := Hero.generate(rng, units, _new_id(), home.culture, "trader")
	boss.clan = clan
	add_character(boss)
	place(boss, c, true)
	c.name = "%s's caravan" % boss.name
	units.raise_into(c, rng, home.culture, "caravan_guard", rng.randi_range(9, 15), Gender.troop_women(world, c.clan))
	c.cargo = db.zeros()
	c.basis = db.zeros()
	c.gold = CARAVAN_GOLD
	c.pos = home.pos
	c.at = home.slot
	c.wait = rng.randf_range(0.0, 24.0) # don't all leave at dawn
	c.apply_skills(Group.DEFAULT_SPEED, Group.DEFAULT_CAPACITY, units)
	return c


## Port towns, and harbour towns of SHIP_TOWN_POP people or more, keep a merchant ship.
const SHIP_TOWN_POP := 15000


func _spawn_ships() -> void:
	for m in markets:
		if m.role != "town" or not m.harbour:
			continue
		if m.settlement["source_kind"] != "port" and m.settlement["population"] < SHIP_TOWN_POP:
			continue
		var c := _make_caravan(m, m.settlement["clan"], true)
		c.naval = true
		# a crew of sailors and a few marines, no outriders
		c.troops = {}
		c.items = {}
		units.raise_into(c, rng, m.culture, "crew", rng.randi_range(6, 11), Gender.troop_women(world, c.clan))
		c.apply_skills(Group.BOAT_SPEED, BOAT_CAPACITY) # at sea, armour and horses don't set the pace
		c.name = "%s's ship" % c.leader().name
		c.pos = world.harbours[m.id]
		groups.append(c)


## Every settlement can raise a levy of its people in war (Population.call_levy); towns and
## castles also keep a garrison of soldiers under a captain (Population.garrison_size).
var garrisons := {} # settlement id -> Group
var armies := {} # lord id -> his army (Lords)
var news: Array[String] = [] # what happened in the world, latest last
var sieges := {} # settlement id -> siege (Sieges)
var player_attacked_by := 0 # a lord's army that has come for the player's band (relieving a siege), for the campaign map
var yielded_to_player: Array[int] = [] # settlements that yielded to the player's siege, for the campaign map
var player_pos := Vector2.INF # where the player is: battles near him are fought round by round
var ref_people := {} # people -> starting population: the references (Population)
var ref_world := 0.0


func _spawn_garrisons() -> void:
	for m in markets:
		var s: Dictionary = m.settlement
		var g := Group.new()
		g.id = _new_id()
		g.kind = "garrison"
		g.faction = m.culture
		g.clan = s.get("clan", "")
		g.landed = true
		g.home = m.id
		g.pos = m.pos
		g.at = m.slot
		units.raise_into(g, rng, m.culture, "garrison", Population.garrison_size(m), Gender.troop_women(world, s.get("clan", "")))
		if s["role"] != "village":
			var captain := Hero.generate(rng, units, _new_id(), m.culture, "warrior")
			captain.clan = g.clan
			add_character(captain)
			place(captain, g, true)
			g.name = "Garrison of %s" % s["name"]
		else:
			g.name = "Levy of %s" % s["name"]
		garrisons[m.id] = g


## A day of rest for the wounded (battle.json "wounds"), faster with Wound Care.
func heal_day(g: Group) -> int:
	if g.wounded.is_empty():
		return 0
	var w: Dictionary = Battle.rules()["wounds"]
	var share := float(w["heal_per_day"]) * (1.0 + 0.2 * g.party_skill("wound_care"))
	return g.heal(units, rng, share, float(w["rider_loses_horse"]), float(w["horse_loses_rank"]))


## Two groups fight. Near the player (or with the player in it, with_player) the battle is
## fought round by round (Battle.close, which also stands in for the player's own battles
## until those get their own system); far away it is settled in one roll (Battle.distant).
## Groups left without soldiers are gone from the map. Returns the battle report.
func fight(a: Group, b: Group, player_pos: Vector2, with_player := false) -> Dictionary:
	var report: Dictionary
	if with_player or Battle.is_close(world, a, b, player_pos):
		report = Battle.close(a, b, units, world, rng)
	else:
		report = Battle.distant(a, b, units, rng)
	return finish_battle(a, b, report, with_player)


## An assault on defenders behind their defences, not fought on the field: their strength
## times `hold` (Sieges.hold).
func fight_assault(a: Group, b: Group, hold: float) -> Dictionary:
	return finish_battle(a, b, Battle.distant(a, b, units, rng, hold), false)


## After any battle: groups left without soldiers leave the map, and the winner gets the
## spoils (AI winners take them at once; the player chooses on the loot screen).
func finish_battle(a: Group, b: Group, report: Dictionary, with_player: bool) -> Dictionary:
	var destroyed := []
	for g in [a, b]:
		if g.troop_count() == 0 and groups.has(g):
			groups.erase(g)
			destroyed.append(g)
	report["destroyed"] = destroyed
	for g in destroyed:
		if g.kind != "lord" and g != player_group: # a lord's army rises again with him in it
			_scatter(g)
	var w: int = report["winner"]
	if w >= 0:
		var loser: Group = [a, b][1 - w]
		var hurt: Array = report.get("wounded", [0, 0])
		report["loot"] = loot_of(loser, loser in destroyed or loser.troop_count() == 0, int(hurt[1 - w]))
		if not with_player:
			take_loot([a, b][w], loser, report["loot"]) # AI winners take all they can: captives to sell, and the rest
		Upkeep.after_battle([a, b][w], true)
		Upkeep.after_battle(loser, false)
	battle_xp(a, b, report)
	return report


## A group is gone: its characters make their way to the nearest settlement.
func _scatter(g: Group) -> void:
	var people: Array[Hero] = []
	people.append_array(g.heroes)
	people.append_array(g.household)
	if people.is_empty():
		return
	var near: Market = null
	for m in markets:
		if not m.ruined and garrisons.has(m.id) and (near == null or m.pos.distance_squared_to(g.pos) < near.pos.distance_squared_to(g.pos)):
			near = m
	for h in people:
		if near != null:
			place(h, garrisons[near.id])
		else:
			leave(h)


## Soldiers learn only in battle (battle.json "xp"): every man still standing gains
## per_enemy_fallen × enemy men fallen / his side's men at the start, and stacks promote.
func battle_xp(a: Group, b: Group, report: Dictionary) -> void:
	var lost: Array = report["lost"]
	var per := float(Battle.rules()["xp"]["per_enemy_fallen"])
	var groups := [a, b]
	for s in 2:
		var g: Group = groups[s]
		var start := g.fit_count() + int(lost[s])
		if start > 0 and int(lost[1 - s]) > 0:
			g.train(per * float(lost[1 - s]) / start, units)


## What can be taken from a beaten group: {"items": {id: n}, "silver": x, "cargo": {good: units},
## "prisoners": {unit key: n}, "slaves": n (the captives it held: all of them if it is wiped out)}.
func loot_of(loser: Group, wiped: bool, wounded_now := 0) -> Dictionary:
	var r: Dictionary = Battle.rules()["loot"]
	var items := {}
	for id in loser.items:
		var n := int(round(int(loser.items[id]) * (1.0 if wiped else float(r["items"]))))
		if n > 0:
			items[id] = n
	var cargo := {}
	for gi in loser.cargo.size():
		var q := loser.cargo[gi] * (1.0 if wiped else float(r["cargo"]))
		if q >= 1.0:
			cargo[gi] = floorf(q)
	return {"items": items, "silver": floorf(loser.gold * (1.0 if wiped else float(r["silver"]))), "cargo": cargo,
		"prisoners": _captives(loser, wounded_now),
		"slaves": int(round(loser.slaves.size() * (1.0 if wiped else float(r["slaves"]))))}


## Of the beaten side's wounded, those wounded in this battle can't get away: unit key -> count.
func _captives(loser: Group, n: int) -> Dictionary:
	var out := {}
	for k in loser.wounded:
		var m := mini(n, int(loser.wounded[k]))
		if m > 0:
			out[k] = m
			n -= m
	return out


## Moves loot from the beaten to the winner: all of `take` that the winner has room for.
## `take` has the shape of loot_of(); returns what was actually taken.
func take_loot(winner: Group, loser: Group, take: Dictionary) -> Dictionary:
	var got := {"items": {}, "silver": 0.0, "cargo": {}, "prisoners": {}, "slaves": 0}
	# prisoners first: their equipment stays behind in the beaten side's inventory
	var cells := winner.captive_room()
	for k in take.get("prisoners", {}):
		var n := mini(mini(int(take["prisoners"][k]), int(loser.wounded.get(k, 0))), cells)
		if n <= 0:
			continue
		loser.wounded[k] = int(loser.wounded[k]) - n
		if int(loser.wounded[k]) <= 0:
			loser.wounded.erase(k)
		loser.remove_men(units, k, n)
		winner.prisoners[k] = int(winner.prisoners.get(k, 0)) + n
		got["prisoners"][k] = n
		cells -= n
	# then the captives they held
	var ns := mini(mini(int(take.get("slaves", 0)), loser.slaves.size()), cells)
	for i in ns:
		winner.slaves.append(loser.slaves.pop_front())
	got["slaves"] = ns
	for id in take.get("items", {}):
		var n := mini(int(take["items"][id]), int(loser.items.get(id, 0)))
		if n > 0:
			loser.add_item(id, -n)
			winner.add_item(id, n)
			got["items"][id] = n
	var silver := minf(float(take.get("silver", 0.0)), loser.gold)
	loser.gold -= silver
	winner.gold += silver
	got["silver"] = silver
	if winner.cargo.size() < db.count():
		winner.cargo = db.zeros()
		winner.basis = db.zeros()
	for gi in take.get("cargo", {}):
		var room := (winner.capacity - winner.cargo_weight(db)) / maxf(db.weight[gi], 0.01)
		var q := minf(minf(float(take["cargo"][gi]), loser.cargo[gi]), floorf(room))
		if q > 0.0:
			loser.cargo[gi] -= q
			winner.cargo[gi] += q
			got["cargo"][gi] = q
	return got


## A group reaching a market sells its prisoners there as slaves, if the market buys them.
func sell_captives(g: Group, slot: int) -> int:
	if g.prisoners.is_empty():
		return 0
	var m: Market = markets[slot]
	return merchants_of(m.id).sell_prisoners(g, g.prisoner_count())


## A settlement's merchants, set up the first time someone asks.
var merchants := {} # settlement id -> Merchants


func merchants_of(settlement_id: int) -> Merchants:
	if not merchants.has(settlement_id):
		var m := Merchants.new()
		m.setup(markets[slot_of[settlement_id]], units)
		merchants[settlement_id] = m
	var mm: Merchants = merchants[settlement_id]
	mm.restock(day, rng)
	return mm


## Every character in the world, by id: relations point at them by id.
var characters := {} # id -> Hero
var player_group: Group # set by the campaign map, so the player's band can be found by id
var _by_gid := {} # group id -> group: a cache for place()


func add_character(h: Hero) -> void:
	characters[h.id] = h


## The group with this id: on the map, a settlement's garrison, or the player's band.
func group_by_id(id: int) -> Group:
	var g: Group = _by_gid.get(id)
	if g != null and g.id == id:
		return g
	_by_gid.clear()
	for x in groups:
		_by_gid[x.id] = x
	for x in garrisons.values():
		_by_gid[x.id] = x
	for x in armies.values():
		_by_gid[x.id] = x
	if player_group != null:
		_by_gid[player_group.id] = player_group
	return _by_gid.get(id)


## Every living character is in a group: a settlement's (its garrison and the households of
## its people), a caravan, an army, a band. Puts `h` in `g`, as one of its heroes (who lead
## and fight) or in its household (family, owned people, passengers), out of wherever it was.
func place(h: Hero, g: Group, as_hero := false) -> void:
	leave(h)
	if as_hero:
		g.heroes.append(h)
	else:
		g.household.append(h)
	h.group_id = g.id
	_by_gid[g.id] = g


func leave(h: Hero) -> void:
	var g := group_by_id(h.group_id) if h.group_id != 0 else null
	if g != null:
		g.heroes.erase(h)
		g.household.erase(h)
	h.group_id = 0


## A settlement's own group (its garrison, or levy, and its households).
func settlement_group(id: int) -> Group:
	return garrisons.get(id)


func character(id: int) -> Hero:
	return characters.get(id)


func _new_id() -> int:
	_next_id += 1
	return _next_id


# --- Time ----------------------------------------------------------------------

## Runs the world for h hours. The daily work of the economy is cut into 24 slices,
## one per hour of the day, so no single frame pays for the whole map.
func advance(h: float) -> void:
	while h > 0.0:
		var next_hour := floorf(hours + 0.0001) + 1.0
		var step := minf(h, next_hour - hours)
		_move(step)
		hours += step
		h -= step
		if hours >= next_hour - 0.0001:
			hours = next_hour
			_hourly(int(next_hour) % 24)
			if int(next_hour) % 24 == 0:
				day += 1


func _move(h: float) -> void:
	for c: Group in groups.duplicate(): # arrivals leave the list
		if c.wait > 0.0:
			c.wait -= h
			continue
		if c.is_moving():
			var arrived := c.advance(h, world)
			if not c.naval: # no roads on the sea: only land travel counts as traffic
				var hx := world.hex_at(c.pos)
				heat[hx] += h
				if c.mode == WorldData.MODE_LAND and world.river[hx] >= 2:
					crossings[hx] = crossings.get(hx, 0.0) + h
			if arrived:
				if not c.journey.is_empty():
					Population.arrive(self, c)
					continue
				if WarbandAI.is_warband(c):
					WarbandAI.on_arrival(self, c)
					continue
				if c.target >= 0:
					sell_captives(c, c.target)
				CaravanAI.on_arrival(self, c)
		elif not c.journey.is_empty():
			Population.arrive(self, c) # no road there: they stop where they are
		elif WarbandAI.is_warband(c):
			pass # WarbandAI.think, hourly
		elif c.target == -1:
			var here: int = c.at if c.at >= 0 else slot_of.get(c.home, 0)
			c.at = here
			CaravanAI.plan_next(self, c, markets[here])


func _hourly(hour: int) -> void:
	var t0 := Time.get_ticks_usec()
	for i in range(hour, markets.size(), 24):
		markets[i].daily()
	for i in range(hour, _pairs.size(), 24):
		_local_trade_pair(_pairs[i])
	for i in range(hour, _peddler_pairs.size(), 24):
		_peddle(_peddler_pairs[i])
	for g in range(hour, db.count(), 24):
		index.refresh_good(g)
	index.rebuild_routes()
	# lords and outlaws think every hour; sieges go on
	for g in groups.duplicate():
		if WarbandAI.is_warband(g) and groups.has(g):
			WarbandAI.think(self, g, hour)
	Sieges.hour(self)
	if hour == 0:
		_wages()
		Population.day(self)
		Lords.day(self)
		WarbandAI.spawn_bandits(self)
		for id in Sieges.day(self):
			var by := group_by_id(int(sieges[id]["by"]))
			if by == player_group:
				yielded_to_player.append(id) # the campaign map opens the spoils
			else:
				Sieges.yield_to(self, id)
				if by != null and by.leader() != null:
					news.append(Hostile.act(self, Hostile.choose(rng), market_of(id), by, by.leader(), false))
				if by != null:
					by.plan = {}
	if hour == 12 and day > 0 and day % ROAD_SEASON_DAYS == 0:
		build_roads()
	_slice_ms += (Time.get_ticks_usec() - t0) / 1000.0
	if hour == 23:
		daily_ms = _slice_ms
		_slice_ms = 0.0


var _slice_ms := 0.0


## Villagers carry surplus to their town or castle and bring back what they lack,
## paid at the average of the two prices. Pairs and the goods each pair could trade
## are worked out once, at setup.
var _pairs: Array = [] # [village Market, centre Market, PackedInt32Array goods]


var _peddler_pairs: Array = [] # [Market, Market, PackedInt32Array goods]


func _build_peddler_pairs() -> void:
	var seen := {}
	for a in markets:
		var near: PackedInt32Array = index.near[a.slot]
		for k in mini(PEDDLER_NEIGHBOURS, near.size()):
			var b := markets[near[k]]
			var key := Vector2i(mini(a.slot, b.slot), maxi(a.slot, b.slot))
			if seen.has(key):
				continue
			seen[key] = true
			var goods := PackedInt32Array()
			for g in db.count():
				var a_side := a.produce[g] > 0.0 or a.desired[g] > 0.0
				var b_side := b.produce[g] > 0.0 or b.desired[g] > 0.0
				if a_side and b_side and (a.produce[g] > 0.0 or b.produce[g] > 0.0 or a.workshops.size() + b.workshops.size() > 0):
					goods.append(g)
			_peddler_pairs.append([a, b, goods, PEDDLER_SHARE])
	# Supply links: producer -> town or castle, for the goods the centre uses.
	var links := {} # Vector2i(producer, centre) -> PackedInt32Array goods
	for c in markets:
		if c.role == "village":
			continue
		for g in db.count():
			if c.desired[g] <= 1.0 or db.is_luxury[g] == 1:
				continue # luxuries travel by caravan
			var found := []
			for p in markets:
				if p != c and p.produce[g] > 0.0:
					var d := p.pos.distance_to(c.pos)
					if d <= SUPPLY_RANGE:
						found.append([d, p.slot])
			found.sort_custom(func(x, y): return x[0] < y[0])
			for i in mini(SUPPLY_SOURCES, found.size()):
				var key := Vector2i(found[i][1], c.slot)
				if not links.has(key):
					links[key] = PackedInt32Array()
				links[key].append(g)
	for key in links:
		var a := markets[key.x]
		var b := markets[key.y]
		var share := PEDDLER_SHARE * (1.0 - 0.7 * a.pos.distance_to(b.pos) / SUPPLY_RANGE)
		_peddler_pairs.append([a, b, links[key], share])


func _peddle(pair: Array) -> void:
	var a: Market = pair[0]
	var b: Market = pair[1]
	var share: float = pair[3]
	for g in pair[2]:
		# Cheap stock tests first; prices only when a move is possible.
		var a_spare := a.stock[g] - a.desired[g] * 0.5
		var b_need := b.desired[g] - b.stock[g]
		if a_spare > 1.0 and b_need > 0.5:
			if b.price(g) > a.price(g) * PEDDLER_GAP:
				_carry(a, b, g, minf(a_spare * share, b_need))
				add_traffic(a.slot, b.slot, 0.05)
			continue
		var b_spare := b.stock[g] - b.desired[g] * 0.5
		var a_need := a.desired[g] - a.stock[g]
		if b_spare > 1.0 and a_need > 0.5 and a.price(g) > b.price(g) * PEDDLER_GAP:
			_carry(b, a, g, minf(b_spare * share, a_need))
			add_traffic(a.slot, b.slot, 0.05)


func _build_pairs() -> void:
	for v in markets:
		if v.role != "village":
			continue
		var c: Market = markets[slot_of.get(v.settlement["bound_to"], v.slot)]
		if c == v:
			continue
		var goods := PackedInt32Array()
		for g in db.count():
			var v_side := v.produce[g] > 0.0 or v.desired[g] > 0.0
			var c_side := c.produce[g] > 0.0 or c.desired[g] > 0.0 or c.workshops.size() > 0
			if v_side and c_side:
				goods.append(g)
		_pairs.append([v, c, goods])


func peddler_pair_count() -> int:
	return _peddler_pairs.size()


func _local_trade_pair(pair: Array) -> void:
	var v: Market = pair[0]
	var c: Market = pair[1]
	if v.ruined or c.ruined:
		return
	add_traffic(v.slot, c.slot, 0.3) # villagers walk to market every day
	for g in pair[2]:
		var vs := v.stock[g] - v.desired[g] * 1.2
		if vs > 0.5:
			var cn := c.desired[g] - c.stock[g]
			if cn > 0.5:
				_carry(v, c, g, minf(vs * LOCAL_SHARE, cn))
				continue
		var cs := c.stock[g] - c.desired[g] * 1.2
		if cs > 0.5:
			var vn := v.desired[g] - v.stock[g]
			if vn > 0.5:
				_carry(c, v, g, minf(cs * LOCAL_SHARE, vn))


func _carry(from: Market, to: Market, g: int, amt: float) -> void:
	if amt <= 0.01:
		return
	from.stock[g] -= amt
	to.stock[g] += amt


func _wages() -> void:
	for g in garrisons.values():
		heal_day(g)
	for c in groups:
		heal_day(c)
		if not c.journey.is_empty() or c.kind == "bandits":
			continue # refugees, settlers and outlaws draw no wages
		c.gold -= c.wages(units)
		if c.gold > CARAVAN_KEEP and c.kind == "caravan":
			var send := (c.gold - CARAVAN_KEEP) * 0.5
			c.gold -= send
			c.sent_home += send
			var owner := c.clan if c.clan != "" else "free:" + str(c.id)
			clan_gold[owner] = clan_gold.get(owner, 0.0) + send
		elif c.gold < 0.0 and c.kind == "caravan":
			# The owners top it up. Counted, so a test can see if caravans lose money.
			bailouts += 1
			c.gold += 1000.0
			c.sent_home -= 1000.0


# --- Roads ---------------------------------------------------------------------

func add_traffic(a: int, b: int, amount: float) -> void:
	var key := Vector2i(mini(a, b), maxi(a, b))
	od[key] = od.get(key, 0.0) + amount


## A caravan setting off on a journey: counts as traffic, more for a heavy load.
func record_trip(c: Group, from_slot: int, to_slot: int) -> void:
	if not c.naval:
		add_traffic(from_slot, to_slot, 1.0 + c.cargo_weight(db) / c.capacity)


func _setup_road_planning() -> void:
	var hx := world.hex
	for i in hx.count():
		if world.terrain[i] > 0.0:
			_plan.add_point(i, hx.centre(i), _plan_weight(i))
	for i in hx.count():
		if not _plan.has_point(i):
			continue
		for j in hx.neighbours(i):
			if j > i and _plan.has_point(j):
				_plan.connect_points(i, j)


## What it costs to build a road through a hex: its terrain, a bridge over a river (bridges
## are expensive, so roads share crossings), and much less where a road already runs.
func _plan_weight(i: int) -> float:
	if world.roads.has_node(i):
		return world.costs[i] / 10.0 * ROAD_REUSE
	return world.costs[i] / 10.0 + BRIDGE_COST.get(int(world.river[i]), 0.0)


## The season's road building: the busiest journeys without a good road get one.
func build_roads() -> int:
	var keys := od.keys()
	keys.sort_custom(func(a, b): return od[a] > od[b])
	var built := 0
	var spent := 0.0
	for key in keys:
		if built >= ROADS_PER_SEASON or spent >= ROAD_BUDGET_PX or od[key] < ROAD_MIN_TRAFFIC:
			break
		var a := markets[key.x]
		var b := markets[key.y]
		if _served_by_road(a.pos, b.pos):
			continue
		var ha: int = world.settlement_hex[a.id]
		var hb: int = world.settlement_hex[b.id]
		if not _plan.has_point(ha) or not _plan.has_point(hb):
			continue
		var hexes := _plan.get_id_path(ha, hb)
		if hexes.size() < 2:
			continue
		var weights := PackedFloat32Array()
		var rivers := PackedByteArray()
		for h in hexes:
			weights.append(world.road_cost(h))
			rivers.append(world.river[h])
		var before := world.roads.length_px
		world.roads.add_path(hexes, weights, rivers)
		for h in hexes:
			_plan.set_point_weight_scale(h, _plan_weight(h))
		spent += world.roads.length_px - before
		built += 1
	for key in od:
		od[key] *= 0.5
	roads_built += built
	_mark_roads()
	return built


func _mark_roads() -> void:
	for m in markets:
		m.on_road = world.roads.nearest(m.pos, 2) >= 0


func note_trip_time(c: Group, actual_days: float, estimate_days: float) -> void:
	var r: Array = trip_ratio_naval if c.naval else trip_ratio
	if estimate_days > 0.0:
		r[0] += actual_days / estimate_days
		r[1] += 1.0


## True if a road already links the two places without a long detour.
func _served_by_road(a: Vector2, b: Vector2) -> bool:
	var ra := world.roads.nearest(a, 2)
	var rb := world.roads.nearest(b, 2)
	if ra < 0 or rb < 0:
		return false
	if ra == rb:
		return true
	var ids := world.roads.route(ra, rb)
	if ids.size() < 2:
		return false
	var length := 0.0
	for i in range(1, ids.size()):
		length += world.roads.node_pos(ids[i - 1]).distance_to(world.roads.node_pos(ids[i]))
	return length <= a.distance_to(b) * 1.5 + 40.0


func save_roads(path: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(world.roads.to_dict()))
	return OK


## A settlement founded during the game (Population.found_village): its market, set up and
## calibrated like the others, its neighbours and its trade with them.
func add_market(s: Dictionary) -> Market:
	var m := Market.new()
	m.setup(db, s, markets.size())
	for g in db.count():
		m.produce[g] *= float(calibration.get("production " + db.goods[g]["id"], 1.0))
	for w in m.workshops:
		w["capacity"] *= float(calibration.get("workshop " + db.goods[db.recipes[w["recipe"]]["output"]]["id"], 1.0))
	m.recompute()
	for g in db.count():
		m.stock[g] = m.desired[g] * 0.8 + m.produce[g] * 6.0
		if db.goods[g]["cat"] == "labour" and m.produce[g] <= 0.0:
			m.stock[g] = 0.0
	slot_of[m.id] = m.slot
	markets.append(m)
	index.add_market(m)
	m.on_road = world.roads.nearest(m.pos, 2) >= 0
	# trade with its town and its neighbours, as at setup
	var c: Market = markets[slot_of.get(s["bound_to"], m.slot)]
	if c != m:
		var goods := PackedInt32Array()
		for g in db.count():
			if (m.produce[g] > 0.0 or m.desired[g] > 0.0) and (c.produce[g] > 0.0 or c.desired[g] > 0.0 or c.workshops.size() > 0):
				goods.append(g)
		_pairs.append([m, c, goods])
	var near: PackedInt32Array = index.near[m.slot]
	for k in mini(PEDDLER_NEIGHBOURS, near.size()):
		var b := markets[near[k]]
		var goods := PackedInt32Array()
		for g in db.count():
			if (m.produce[g] > 0.0 or m.desired[g] > 0.0) and (b.produce[g] > 0.0 or b.desired[g] > 0.0):
				goods.append(g)
		_peddler_pairs.append([m, b, goods, PEDDLER_SHARE])
	return m


# --- Queries --------------------------------------------------------------------

func market_of(settlement_id: int) -> Market:
	return markets[slot_of[settlement_id]]


func caravans() -> Array[Group]:
	var out: Array[Group] = []
	for g in groups:
		if g.kind == "caravan":
			out.append(g)
	return out

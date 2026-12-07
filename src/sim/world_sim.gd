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
var unreachable := {} # Vector2i(from slot, to slot) -> true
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
	rng.seed = seed
	traded = db.zeros()
	for s in world.settlements:
		var m := Market.new()
		m.setup(db, s, markets.size())
		slot_of[s["id"]] = m.slot
		markets.append(m)
	calibrate()
	index.setup(db, markets)
	_build_pairs()
	_build_peddler_pairs()
	_spawn_caravans()


# --- Calibration ------------------------------------------------------------

## Supply over demand that calibration aims for, by kind of good.
const TARGET := {"food": 1.1, "drink": 1.15, "material": 1.25, "craft": 1.2, "animal": 1.1, "luxury": 0.95}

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
		m.gold = m.income * 10.0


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
	c.heroes.append(boss)
	c.name = "%s's caravan" % boss.name
	c.add_troops("caravan_guard", rng.randi_range(5, 9))
	c.add_troops("caravan_rider", rng.randi_range(1, 3))
	c.add_troops(units.recruit_of(home.culture), rng.randi_range(2, 5))
	c.items = {"iron_spear": 4, "round_shield": 4, "horse": 2}
	c.cargo = db.zeros()
	c.basis = db.zeros()
	c.gold = CARAVAN_GOLD
	c.pos = home.pos
	c.at = home.slot
	c.wait = rng.randf_range(0.0, 24.0) # don't all leave at dawn
	return c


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
	for c in groups:
		if c.wait > 0.0:
			c.wait -= h
			continue
		if c.is_moving():
			if c.advance(h, world.cell_px):
				CaravanAI.on_arrival(self, c)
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
	if hour == 0:
		_wages()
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
			continue
		var b_spare := b.stock[g] - b.desired[g] * 0.5
		var a_need := a.desired[g] - a.stock[g]
		if b_spare > 1.0 and a_need > 0.5 and a.price(g) > b.price(g) * PEDDLER_GAP:
			_carry(b, a, g, minf(b_spare * share, a_need))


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
	var p := (from.price(g) + to.price(g)) * 0.5
	var pay := amt * p
	if pay > to.gold:
		amt *= to.gold / pay
		pay = to.gold
	if amt <= 0.01:
		return
	from.stock[g] -= amt
	to.stock[g] += amt
	from.gold += pay
	to.gold -= pay


func _wages() -> void:
	for c in groups:
		c.gold -= c.wages(units)
		if c.gold > CARAVAN_KEEP:
			var send := (c.gold - CARAVAN_KEEP) * 0.5
			c.gold -= send
			c.sent_home += send
			var owner := c.clan if c.clan != "" else "free:" + str(c.id)
			clan_gold[owner] = clan_gold.get(owner, 0.0) + send
		elif c.gold < 0.0:
			# The owners top it up. Counted, so a test can see if caravans lose money.
			bailouts += 1
			c.gold += 1000.0
			c.sent_home -= 1000.0


# --- Queries --------------------------------------------------------------------

func market_of(settlement_id: int) -> Market:
	return markets[slot_of[settlement_id]]


func caravans() -> Array[Group]:
	var out: Array[Group] = []
	for g in groups:
		if g.kind == "caravan":
			out.append(g)
	return out

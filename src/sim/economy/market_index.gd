class_name MarketIndex
extends RefCounted
## What traders "know" about the whole map, rebuilt once a day from yesterday's prices.
## This is how a caravan avoids looking at every settlement on every decision:
##
##  - near[m]      the NEAR closest markets to market m (fixed, computed once)
##  - sellers[g]   the TOP markets where good g is cheapest and in stock
##  - buyers[g]    the TOP markets that pay most for good g
##  - routes       the best (seller -> buyer) runs on the map, all goods together
##
## A caravan deciding where to go looks at its neighbours, the buyers of what it carries or
## could buy here, and if nothing pays, the best known route. About 60 candidates, not 563.

const NEAR := 24
const TOP := 10
const ROUTES := 60
const LOAD := 300.0 # a caravan's capacity, for judging what a run is worth
const MIN_STOCK := 4.0

var db: EconomyDB
var markets: Array[Market]
var near: Array[PackedInt32Array] = []
var near_harbour := {} # harbour slot -> the NEAR closest other harbours
var sellers: Array[PackedInt32Array] = []
var buyers: Array[PackedInt32Array] = []
var routes: Array[Dictionary] = [] # {good, from, to, margin, score}


func setup(p_db: EconomyDB, p_markets: Array[Market]) -> void:
	db = p_db
	markets = p_markets
	_build_near()
	refresh()


func _build_near() -> void:
	near.clear()
	for a in markets:
		var ds := []
		for b in markets:
			if a != b:
				ds.append([a.pos.distance_squared_to(b.pos), b.slot])
		ds.sort_custom(func(x, y): return x[0] < y[0])
		var ids := PackedInt32Array()
		for i in mini(NEAR, ds.size()):
			ids.append(ds[i][1])
		near.append(ids)


## A market added during the game: its nearest neighbours (theirs stay as they were).
func add_market(m: Market) -> void:
	var ds := []
	for b in markets:
		if b != m:
			ds.append([m.pos.distance_squared_to(b.pos), b.slot])
	ds.sort_custom(func(x, y): return x[0] < y[0])
	var ids := PackedInt32Array()
	for i in mini(NEAR, ds.size()):
		ids.append(ds[i][1])
	near.append(ids)


## Rebuild everything (at setup).
func build_near_harbour() -> void:
	near_harbour.clear()
	var hs: Array[Market] = []
	for m in markets:
		if m.harbour:
			hs.append(m)
	for a in hs:
		var ds := []
		for b in hs:
			if a != b:
				ds.append([a.pos.distance_squared_to(b.pos), b.slot])
		ds.sort_custom(func(x, y): return x[0] < y[0])
		var ids := PackedInt32Array()
		for i in mini(NEAR, ds.size()):
			ids.append(ds[i][1])
		near_harbour[a.slot] = ids


func refresh() -> void:
	sellers.clear()
	buyers.clear()
	_routes_by_good.clear()
	for g in db.count():
		sellers.append(PackedInt32Array())
		buyers.append(PackedInt32Array())
		_routes_by_good.append([])
	for g in db.count():
		refresh_good(g)
	rebuild_routes()


var _routes_by_good: Array = []


## Re-read one good everywhere: yesterday's price, top sellers and buyers, its best runs.
## WorldSim calls this for a few goods each hour, so the work is spread over the day.
func refresh_good(g: int) -> void:
	var base := db.base_price[g]
	var s_ids := PackedInt32Array()
	var s_p := PackedFloat32Array()
	var b_ids := PackedInt32Array()
	var b_p := PackedFloat32Array()
	for i in markets.size():
		var m := markets[i]
		var st := m.stock[g]
		var want := m.desired[g]
		var full := m.ref[g]
		# Market.mult(), inlined: this loop runs for every market and good.
		var k: float
		if full < 0.01:
			k = Market.MIN_MULT if st > 0.0 else 0.6
		else:
			var fill := st / full
			k = 2.0 - fill if fill <= 1.0 else maxf(Market.MIN_MULT, 1.0 - 0.5 * (fill - 1.0))
		var p := base * k
		m.snapshot[g] = p
		if st >= MIN_STOCK and (s_ids.size() < TOP or p < s_p[s_p.size() - 1]):
			var at := s_p.bsearch(p)
			s_p.insert(at, p)
			s_ids.insert(at, i)
			if s_ids.size() > TOP:
				s_p.resize(TOP)
				s_ids.resize(TOP)
		if want > 0.01 and st < want * 0.9 and (b_ids.size() < TOP or p > -b_p[b_p.size() - 1]):
			var at := b_p.bsearch(-p)
			b_p.insert(at, -p)
			b_ids.insert(at, i)
			if b_ids.size() > TOP:
				b_p.resize(TOP)
				b_ids.resize(TOP)
	sellers[g] = s_ids
	buyers[g] = b_ids
	_routes_by_good[g] = _find_routes(g, s_ids, b_ids)


func rebuild_routes() -> void:
	routes.clear()
	for list in _routes_by_good:
		routes.append_array(list)
	routes.sort_custom(func(x, y): return x["score"] > y["score"])
	if routes.size() > ROUTES:
		routes.resize(ROUTES)


## Best runs for one good, by what a full caravan would earn per distance: margin times the
## units it could really sell (stock at the source, room in the buyer's need, its capacity).
## Keeps the best 3, so bulk goods compete fairly with luxuries.
func _find_routes(g: int, s_ids: PackedInt32Array, b_ids: PackedInt32Array) -> Array:
	var w := maxf(0.3, db.weight[g])
	var out := []
	for s in s_ids:
		var src := markets[s]
		for b in b_ids:
			if s == b:
				continue
			var dst := markets[b]
			var margin := dst.snapshot[g] * CaravanAI.RESALE - src.snapshot[g]
			if margin <= 0.0:
				continue
			var units := minf(src.stock[g] * 0.6, minf(LOAD / w, maxf(0.0, dst.desired[g] * 1.2 - dst.stock[g])))
			if units < 1.0:
				continue
			var dist := src.pos.distance_to(dst.pos) + 200.0
			out.append({"good": g, "from": s, "to": b, "margin": margin, "score": margin * units / dist})
	out.sort_custom(func(x, y): return x["score"] > y["score"])
	if out.size() > 3:
		out.resize(3)
	return out

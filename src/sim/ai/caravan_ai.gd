class_name CaravanAI
extends RefCounted
## How a caravan earns its silver.
##
## On arrival it sells what fetches more than it paid, then picks its next destination:
##  1. candidates = its 24 nearest markets + the top buyers of what it carries
##     + the top buyers of what is cheap right here (MarketIndex), about 60 places;
##  2. for each, estimate the gain: cargo sold there, plus goods bought here that sell
##     there, filled greedily by margin per weight within capacity and silver,
##     divided by days on the road, minus wages for those days;
##  3. if nothing pays, run empty to the start of the best known route on the map;
##  4. if even that fails, go home.
## Prices it plans with are yesterday's (the snapshot): it is "kinda" omniscient.
## On arrival, real prices may have moved; it adapts.

const SLIP := 0.8 # share of an estimated margin it expects to really earn
const RESALE := 0.95 # it plans to sell at most at this share of the destination price
const RESERVE := 300.0 # silver kept back for wages
const MIN_GAIN_PER_DAY := 15.0
const MIN_TRIP_GAIN := 400.0 # not worth loading the mules for less: wait for a better chance
const WAIT_HOURS := 12.0
const LOAD_TRIES := [1.0, 0.5, 0.25] # load sizes tried, as shares of the most a place could take
const DWELL_HOURS := 6.0
const CHEAP_GOODS := 8


static func on_arrival(sim: WorldSim, c: Group) -> void:
	var m := sim.markets[c.target]
	if c.plan.has("eta"):
		sim.note_trip_time(c, (sim.hours - float(c.plan["left"])) / 24.0, float(c.plan["eta"]))
	_release(sim, c)
	c.at = m.slot
	c.target = -1
	c.visited.append(m.slot)
	if c.visited.size() > 4:
		c.visited.remove_at(0)
	sell(sim, c, m)
	plan_next(sim, c, m)


static func sell(sim: WorldSim, c: Group, m: Market) -> void:
	var stale := int(c.plan.get("stale", 0))
	for g in c.cargo.size():
		if c.cargo[g] < 0.5:
			continue
		# Normally only at a profit; cargo carried too long goes for less.
		var floor_price := c.basis[g] * (1.03 if stale < 3 else 0.6)
		var r: Array = m.buy_from_trader(g, c.cargo[g], floor_price)
		if r[0] <= 0.0:
			continue
		c.cargo[g] -= r[0]
		c.gold += r[1]
		c.profit += r[1] - r[0] * c.basis[g]
		sim.traded[g] += r[0]
		if c.cargo[g] < 0.5:
			c.cargo[g] = 0.0
			c.basis[g] = 0.0
	var left := c.cargo_weight(sim.db)
	c.plan["stale"] = stale + 1 if left > 1.0 else 0


static func plan_next(sim: WorldSim, c: Group, here: Market) -> void:
	var db := sim.db
	var cand := {}
	for s in (sim.index.near_harbour.get(here.slot, PackedInt32Array()) if c.naval else sim.index.near[here.slot]):
		cand[s] = true
	# Goods worth carrying away from here: the CHEAP_GOODS cheapest against their usual price.
	var here_prices := PackedFloat32Array()
	var cheap := []
	for g in db.count():
		var p := here.price(g)
		here_prices.append(p)
		if here.stock[g] >= 3.0 and p < db.base_price[g] * 0.95:
			cheap.append([p / db.base_price[g], g])
	cheap.sort_custom(func(a, b): return a[0] < b[0])
	var on_sale := PackedInt32Array()
	for i in mini(CHEAP_GOODS, cheap.size()):
		on_sale.append(cheap[i][1])
	for g in db.count():
		if c.cargo[g] >= 1.0 or g in on_sale:
			for b in sim.index.buyers[g]:
				cand[b] = true
	cand.erase(here.slot)
	var best := {}
	var best_score := -INF
	var blocked := _blocked(sim, c)
	for d in cand:
		if blocked.has(Vector2i(here.slot, d)):
			continue
		if c.naval and not sim.markets[d].harbour:
			continue
		var e := evaluate(sim, c, here, sim.markets[d], here_prices, on_sale)
		var score: float = e["score"]
		if d in c.visited:
			score *= 0.5
		if score > best_score:
			best_score = score
			best = e
	sim.decisions += 1
	sim.candidates_seen += cand.size()

	# Compare with fetching something from where it is cheapest (mines, herds, ports).
	var route := _best_route(sim, c, here)
	var route_score: float = route.get("value", -INF)
	if best_score >= MIN_GAIN_PER_DAY and best_score >= route_score:
		c.plan["idle"] = 0
		_buy(sim, c, here, best["buys"])
		_go(sim, c, best["to"], "trade")
		return
	if not route.is_empty():
		_go(sim, c, route["from"], "fetch " + sim.db.good_name(route["good"]))
		return
	# Nothing worth the road: wait for prices to move, and go home only after a long wait.
	c.plan["idle"] = int(c.plan.get("idle", 0)) + 1
	if c.plan["idle"] >= 6 and here.id != c.home:
		c.plan["idle"] = 0
		_go(sim, c, sim.slot_of.get(c.home, here.slot), "home")
		return
	c.wait = WAIT_HOURS


## Estimated silver per day of going from `here` to `dest`. Returns
## {score, to, buys: [[good, units, max_price]]}.
static func evaluate(sim: WorldSim, c: Group, here: Market, dest: Market, here_prices: PackedFloat32Array, on_sale: PackedInt32Array) -> Dictionary:
	var db := sim.db
	var days := travel_days(sim, c, here, dest)
	var gain := 0.0
	var free := c.capacity - c.cargo_weight(db)
	var silver := maxf(0.0, c.gold - RESERVE)
	# What we already carry: sold at the average price of selling that many units there.
	for g in db.count():
		if c.cargo[g] >= 1.0:
			var best_g := 0.0
			for f in LOAD_TRIES:
				var q: float = minf(c.cargo[g], _absorb(dest, g)) * f
				if q < 1.0:
					continue
				best_g = maxf(best_g, (_sell_avg(db, dest, g, q) - c.basis[g]) * q)
			gain += best_g
	# What we could buy here for there: each good at the load size that earns most, once
	# buying pushes the price up here and selling pushes it down there.
	var options := []
	for g in on_sale:
		var q_max := minf(here.stock[g] * 0.6, _absorb(dest, g))
		if q_max < 1.0:
			continue
		var best := [0.0, 0.0, 0.0, 0.0] # gain, units, avg buy price, avg sell price
		for f in LOAD_TRIES:
			var q: float = q_max * f
			if q < 1.0:
				continue
			var buy := db.base_price[g] * here.mult(g, here.stock[g] - q * 0.5)
			var sell := _sell_avg(db, dest, g, q)
			if (sell - buy) * q > best[0]:
				best = [(sell - buy) * q, q, buy, sell]
		if best[0] > 0.0:
			options.append([best[0] / (best[1] * maxf(0.3, db.weight[g])), g, best])
	options.sort_custom(func(x, y): return x[0] > y[0])
	var buys := []
	for o in options:
		if free <= 0.5 or silver <= 10.0:
			break
		var g: int = o[1]
		var plan: Array = o[2]
		var w := maxf(0.3, db.weight[g])
		var units: float = minf(plan[1], minf(free / w, silver / plan[2]))
		if units < 1.0:
			continue
		free -= units * w
		silver -= units * plan[2]
		gain += units * (plan[3] - plan[2])
		buys.append([g, units, plan[3]]) # never pay more than we expect to sell for
	var score := gain * SLIP / days - c.wages(sim.units)
	if gain * SLIP < MIN_TRIP_GAIN:
		score = minf(score, 0.0)
	return {"score": score, "to": dest.slot, "buys": buys}


## Rough travel time without pathfinding: distance, times the terrain sampled along the way
## (a road near both ends makes it quick), with a margin for winding paths.
static func travel_days(sim: WorldSim, c: Group, from: Market, to: Market) -> float:
	var w := sim.world
	var a := from.pos
	var b := to.pos
	var dist := a.distance_to(b)
	var factor := 1.0
	if c.naval:
		factor = 1.35 # coasts and capes in the way
	else:
		var total := 0.0
		for i in 8:
			var p := a.lerp(b, (i + 0.5) / 8.0)
			total += w.cost_at(p) if w.is_land(p) else 2.0 # hexes sampled on the way; water: a detour
		factor = 0.6 * total / 8.0 + 0.4 # real paths go around the worst ground
		if from.on_road and to.on_road:
			factor = minf(factor, 0.75)
		factor *= 1.6 # winding paths, lakes, fords, detours: measured over long runs
	return dist * factor / (c.speed * w.cell_px) + 0.3


## Average price we'd get selling q units at m (it falls as we sell), less the haircut.
static func _sell_avg(db: EconomyDB, m: Market, g: int, q: float) -> float:
	return db.base_price[g] * m.mult(g, m.stock[g] + m.incoming[g] + q * 0.5) * RESALE


## How many units a market would take before its price falls below normal, counting what
## other caravans have already promised to bring (so they don't all chase the same buyer).
static func _absorb(m: Market, g: int) -> float:
	return maxf(0.0, m.desired[g] * 1.2 - m.stock[g] - m.incoming[g])


## Books the goods we mean to sell at our destination; released on arrival.
static func _book(sim: WorldSim, c: Group, slot: int) -> void:
	var m := sim.markets[slot]
	var booked := []
	for g in c.cargo.size():
		if c.cargo[g] >= 1.0:
			var n := minf(c.cargo[g], _absorb(m, g))
			if n > 0.0:
				m.incoming[g] += n
				booked.append([g, n])
	c.plan["booked"] = booked
	c.plan["booked_at"] = slot


static func _release(sim: WorldSim, c: Group) -> void:
	var slot: int = c.plan.get("booked_at", -1)
	if slot < 0:
		return
	var m := sim.markets[slot]
	for b in c.plan.get("booked", []):
		m.incoming[b[0]] = maxf(0.0, m.incoming[b[0]] - b[1])
	c.plan.erase("booked")
	c.plan.erase("booked_at")


static func _buy(sim: WorldSim, c: Group, here: Market, buys: Array) -> void:
	for b in buys:
		var g: int = b[0]
		var r: Array = here.sell_to_trader(g, b[1], b[2], maxf(0.0, c.gold - RESERVE))
		if r[0] <= 0.0:
			continue
		var total: float = c.cargo[g] + r[0]
		c.basis[g] = (c.basis[g] * c.cargo[g] + r[1]) / total
		c.cargo[g] = total
		c.gold -= r[1]


static func _best_route(sim: WorldSim, c: Group, here: Market) -> Dictionary:
	var best := {}
	var best_score := 0.0
	for r in sim.index.routes:
		var a := sim.markets[r["from"]]
		var b := sim.markets[r["to"]]
		if a == here or _blocked(sim, c).has(Vector2i(here.slot, a.slot)):
			continue
		if c.naval and not (a.harbour and b.harbour):
			continue
		var g: int = r["good"]
		# the run's real worth: load sizes tried with prices moving on both ends
		var q_max := minf(a.stock[g] * 0.6, minf(c.capacity / maxf(0.3, sim.db.weight[g]), _absorb(b, g)))
		var gain := 0.0
		for f in LOAD_TRIES:
			var q: float = q_max * f
			if q < 1.0:
				continue
			var buy := sim.db.base_price[g] * a.mult(g, a.stock[g] - q * 0.5)
			gain = maxf(gain, (_sell_avg(sim.db, b, g, q) - buy) * q)
		if gain * SLIP < MIN_TRIP_GAIN:
			continue
		var days := travel_days(sim, c, here, a) + travel_days(sim, c, a, b)
		var score: float = gain * SLIP / days - c.wages(sim.units)
		if score > best_score:
			best_score = score
			best = r.duplicate()
			best["value"] = score
	return best


static func _blocked(sim: WorldSim, c: Group) -> Dictionary:
	return sim.unreachable_by_boat if c.naval else sim.unreachable


static func _go(sim: WorldSim, c: Group, slot: int, why: String) -> void:
	var dest := sim.markets[slot]
	var route := sim.world.find_route(c.pos, dest.pos, c.naval)
	var path: PackedVector2Array = route["points"]
	if path.is_empty() or path[path.size() - 1].distance_to(dest.pos) > 2.0:
		# Over the sea for a land caravan, another sea for a boat: remember and stay a day.
		if c.at >= 0:
			_blocked(sim, c)[Vector2i(c.at, slot)] = true
		c.wait = 24.0
		return
	if c.at >= 0 and why != "home":
		sim.record_trip(c, c.at, slot)
	c.set_route(route)
	if c.at >= 0:
		c.plan["eta"] = travel_days(sim, c, sim.markets[c.at], dest)
		c.plan["left"] = sim.hours + DWELL_HOURS
	c.target = slot
	_release(sim, c)
	_book(sim, c, slot)
	c.at = -1
	c.wait = DWELL_HOURS
	c.plan["why"] = why
	c.plan["to"] = slot
	if why == "trade" or why.begins_with("fetch"):
		c.trips += 1

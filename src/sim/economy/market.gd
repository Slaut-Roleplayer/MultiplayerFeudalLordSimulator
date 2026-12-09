class_name Market
extends RefCounted
## The market of one settlement: what it holds, makes, eats and pays.
##
## Price of a good = base price x a factor from how well the settlement's need is filled:
##   nothing in stock -> x2.0 (+100%), exactly what it wants -> x1.0, twice that or more -> x0.5 (-50%).
## "What it wants" (desired) is BUFFER_DAYS of consumption plus workshop inputs.
## A good nobody here uses sells for x0.5 and buys at x0.6: caravans can't dump it here.

const BUFFER_DAYS := 20.0
## Only part of what people make and use goes through the market: most food is eaten
## where it grows, most cloth is woven at home. These shares keep market volumes at a
## size caravans can actually move.
const MARKET_SHARE := {"food": 0.06, "drink": 0.15, "material": 0.3, "craft": 0.4, "animal": 0.5, "luxury": 1.0, "labour": 0.5}
const WORKSHOP_SHARE := 0.35
const GOLD_DAYS := 30.0
const STOCK_CAP_DAYS := 40.0
const MIN_MULT := 0.5
const MAX_MULT := 2.0
## Natural limits. Below a full stock people ration: consumption falls and stops when only
## RESERVE of the full stock is left, so the price tops out near +66.6%. Above it they use
## more, and producers cut back from LEAN_START to nothing at GLUT, so the price bottoms
## out near -33.3%. Only outside pressure (traders emptying a reserve, a caravan dumping a
## cargo, later raids and sieges) pushes prices to the hard limits of -50% and +100%.
const RESERVE := 1.0 / 3.0
const LEAN_START := 4.0 / 3.0
const GLUT := 5.0 / 3.0
const PLENTY_USE := 0.15 # extra use per unit of fill above 1
## Producers keep this many days of a good they don't use themselves, for traders to buy.
const TRADE_STOCK_DAYS := 60.0

var db: EconomyDB
var settlement: Dictionary
var id := 0 # settlement id
var slot := 0 # index in WorldSim.markets
var pos := Vector2.ZERO
var culture := ""
var role := ""
var pop_k := 1.0 # population / 1000 (with its district)
var people := 0.0 # the settlement's population (see Population)
var ref_people := 0.0 # its reference population: the starting one
var ruined := false
var harbour := false # boats can dock here
var on_road := false # a road passes close by (refreshed when roads are built)

var stock := PackedFloat32Array()
var produce := PackedFloat32Array() # per day, direct production
var consume := PackedFloat32Array() # per day, people's needs
var desired := PackedFloat32Array()
var ref := PackedFloat32Array() # "full stock": desired, or TRADE_STOCK_DAYS of output for goods nobody here uses
var snapshot := PackedFloat32Array() # yesterday's prices, what traders "know"
var incoming := PackedFloat32Array() # goods caravans on the road have promised to bring
var workshops: Array[Dictionary] = [] # {recipe: int, capacity: float (output/day)}
var gold := 0.0
## Silver earned each day by the people's work and taxes, whatever the market does:
## a share of the value of what they make. Savings are capped at GOLD_DAYS of income.
var income := 0.0
var food_filled := 1.0 # share of yesterday's food needs that were met
var made_today := PackedFloat32Array() # workshop output, for reports


func setup(p_db: EconomyDB, s: Dictionary, slot_index: int) -> void:
	db = p_db
	settlement = s
	id = s["id"]
	slot = slot_index
	pos = s["pos"]
	culture = s["faction"]
	role = s["role"]
	var district_pop := 0.0
	for d in s.get("district", []):
		district_pop += float(d["pop"])
	pop_k = maxf(0.05, (s["population"] + district_pop) / 1000.0)
	people = float(s["population"])
	ref_people = float(s.get("ref_population", people))
	stock = db.zeros()
	produce = db.zeros()
	consume = db.zeros()
	desired = db.zeros()
	ref = db.zeros()
	incoming = db.zeros()
	made_today = db.zeros()
	_setup_consumption()
	_setup_production()
	_setup_food()
	_setup_workshops()
	for g in db.count():
		var share: float = MARKET_SHARE[db.goods[g]["cat"]]
		produce[g] *= share
		consume[g] *= share
	for w in workshops:
		w["capacity"] *= WORKSHOP_SHARE
	recompute()
	gold = income * 10.0
	# Start roughly in balance, with a few days of production on hand.
	for g in db.count():
		stock[g] = desired[g] * 0.8 + produce[g] * 6.0
	snapshot = db.zeros()
	refresh_snapshot()


func _setup_consumption() -> void:
	var c: Dictionary = db.cultures.get(culture, db.cultures["torc"])
	var needs: PackedFloat32Array = c["needs"]
	var extra := db.town_extra if role != "village" else 1.0
	for g in db.count():
		var n := needs[g]
		# Villages brew and press their own drink.
		if role == "village" and db.goods[g]["cat"] == "drink":
			n = 0.0
		consume[g] = n * extra * pop_k
		# Labour (slaves): taken in, and in some places brought to market, by role.
		if db.goods[g].has("demand_per_1000"):
			consume[g] = float(db.goods[g]["demand_per_1000"].get(role, 0.0)) * pop_k
		if db.goods[g].has("supply_per_1000"):
			produce[g] = float(db.goods[g]["supply_per_1000"].get(role, 0.0)) * pop_k
		# Towns buy a little of every luxury, even foreign ones; villages don't.
		if role == "town" and db.is_luxury[g] == 1 and needs[g] == 0.0:
			consume[g] = db.exotic_luxury * pop_k


## Food: half the people's usual basket, half what the district actually grows.
## Herders who farm a little eat some grain; fishing villages eat more fish.
func _setup_food() -> void:
	var c: Dictionary = db.cultures.get(culture, db.cultures["torc"])
	var food: PackedFloat32Array = c["food"]
	var basket := 0.0
	for g in db.count():
		basket += food[g]
	var grown := 0.0
	for g in db.count():
		if db.is_food[g] == 1:
			grown += produce[g]
	var need := basket * pop_k
	for g in db.count():
		if db.is_food[g] == 1:
			var own := produce[g] / grown if grown > 0.0 else food[g] / basket
			consume[g] += need * (0.5 * food[g] / basket + 0.5 * own)


## The settlement and the smaller places of its district, as producers.
func _members() -> Array:
	var own := {"pop": float(settlement["population"]), "livelihood": settlement.get("livelihood", ""),
		"food": settlement.get("food", ""), "produces": settlement.get("produces", [])}
	var out := [own]
	out.append_array(settlement.get("district", []))
	return out


func _setup_production() -> void:
	var c: Dictionary = db.cultures.get(culture, db.cultures["torc"])
	var food: PackedFloat32Array = c["food"]
	var food_per_k := 0.0
	for g in db.count():
		food_per_k += food[g]
	for mem in _members():
		var k: float = maxf(0.05, float(mem["pop"]) / 1000.0)
		var lv: String = mem["livelihood"]
		# Staple food: a share of what they eat, split by livelihood.
		var factor: float = db.food_status.get(mem["food"], 1.0)
		var shares := {}
		for key in db.livelihood_food:
			if lv.contains(key):
				for g in db.livelihood_food[key]:
					shares[g] = shares.get(g, 0.0) + db.livelihood_food[key][g]
		if shares.is_empty():
			for g in db.count():
				if food[g] > 0.0:
					shares[g] = food[g]
		var total := 0.0
		for g in shares:
			total += shares[g]
		for g in shares:
			produce[g] += food_per_k * k * factor * shares[g] / total
		# By-products of the way they live (wool from herds, hides from hunting...).
		for key in db.livelihood_goods:
			if lv.contains(key):
				for g in db.livelihood_goods[key]:
					produce[g] += db.livelihood_goods[key][g] * k
		# Home crafts in the villages.
		if role == "village":
			produce[db.gi("cloth")] += 0.06 * k
			produce[db.gi("pottery")] += 0.06 * k
		# What the source world says they produce.
		for p in mem["produces"]:
			var spec: Dictionary = db.products.get(p, {})
			if spec.has("good"):
				produce[spec["good"]] += spec["rate"] * k


func _setup_workshops() -> void:
	var cap := {} # recipe -> output per day
	for mem in _members():
		var k: float = maxf(0.05, float(mem["pop"]) / 1000.0)
		for p in mem["produces"]:
			var spec: Dictionary = db.products.get(p, {})
			if spec.has("workshop"):
				var r: int = spec["workshop"]
				cap[r] = cap.get(r, 0.0) + db.recipes[r]["rate"] * k
	# Every town has smiths, tanners, potters and weavers, and brews if its people drink.
	if role == "town":
		var basics := ["smithy", "tannery", "potters", "weavers"]
		if consume[db.gi("beer")] > 0.0:
			basics.append("brewery")
		for id in basics:
			var r: int = db.recipe_index[id]
			cap[r] = maxf(cap.get(r, 0.0), db.recipes[r]["rate"] * pop_k * 0.6)
	for r in cap:
		workshops.append({"recipe": r, "capacity": cap[r]})


## Desired stock and income follow production, consumption and workshops.
## Call again after changing any of them (WorldSim's calibration does).
func recompute() -> void:
	_update_desired()
	for g in db.count():
		ref[g] = desired[g] if desired[g] > 0.01 else produce[g] * TRADE_STOCK_DAYS
	income = 20.0 + pop_k * 2.0
	for g in db.count():
		income += produce[g] * db.base_price[g] * 0.5
	for w in workshops:
		income += w["capacity"] * db.base_price[db.recipes[w["recipe"]]["output"]] * 0.5


func _update_desired() -> void:
	for g in db.count():
		desired[g] = consume[g] * BUFFER_DAYS
	for w in workshops:
		var rec: Dictionary = db.recipes[w["recipe"]]
		for v in rec["variants"]:
			for inp in v["inputs"]:
				desired[inp[0]] += inp[1] * w["capacity"] * BUFFER_DAYS / rec["variants"].size()


# --- Prices ------------------------------------------------------------------

func price(g: int) -> float:
	return db.base_price[g] * mult(g, stock[g])


func mult(g: int, s: float) -> float:
	var want := ref[g]
	if want < 0.01:
		return MIN_MULT if s > 0.0 else 0.6
	var fill := s / want
	if fill <= 1.0:
		return MAX_MULT - (MAX_MULT - 1.0) * fill
	return maxf(MIN_MULT, 1.0 - (1.0 - MIN_MULT) * (fill - 1.0))


func refresh_snapshot() -> void:
	for g in db.count():
		snapshot[g] = price(g)


## A trader buys up to qty units, paying at most max_unit_price per unit and spending at most
## max_gold. Prices rise as the stock falls. Returns [units, silver spent].
func sell_to_trader(g: int, qty: float, max_unit_price: float, max_gold: float) -> Array:
	var got := 0.0
	var spent := 0.0
	var step := maxf(1.0, qty / 10.0)
	while got < qty and stock[g] >= 1.0:
		var n := minf(step, minf(qty - got, stock[g]))
		var p := db.base_price[g] * mult(g, stock[g] - n * 0.5)
		if p > max_unit_price or spent + p * n > max_gold:
			break
		stock[g] -= n
		got += n
		spent += p * n
	gold += spent
	return [got, spent]


## A trader sells up to qty units, accepting no less than min_unit_price. The market
## pays from its own silver. Returns [units, silver received].
func buy_from_trader(g: int, qty: float, min_unit_price: float) -> Array:
	var sold := 0.0
	var earned := 0.0
	var step := maxf(1.0, qty / 10.0)
	while sold < qty:
		var n := minf(step, qty - sold)
		var p := db.base_price[g] * mult(g, stock[g] + n * 0.5)
		if p < min_unit_price or p * n > gold:
			break
		stock[g] += n
		gold -= p * n
		sold += n
		earned += p * n
	return [sold, earned]


# --- The day -------------------------------------------------------------------

## How much of their usual output producers make at this fill: all of it up to
## LEAN_START, nothing at GLUT.
static func supply_factor(fill: float) -> float:
	return clampf((GLUT - fill) / (GLUT - LEAN_START), 0.0, 1.0)


## How much of their usual need people use at this fill: nothing at RESERVE, all of it
## at a full stock, a little more when there is plenty.
static func use_factor(fill: float) -> float:
	if fill <= 1.0:
		return clampf((fill - RESERVE) / (1.0 - RESERVE), 0.0, 1.0)
	return 1.0 + PLENTY_USE * (minf(fill, GLUT) - 1.0)


func fill(g: int) -> float:
	return stock[g] / ref[g] if ref[g] > 0.01 else 1.0


## The population changed: what its people make, use and earn scales with them.
func set_people(n: float) -> void:
	n = maxf(0.0, n)
	var old := pop_k
	people = n
	settlement["population"] = int(round(n))
	pop_k = maxf(0.05, (n + _district_pop()) / 1000.0)
	var k := pop_k / old
	if absf(k - 1.0) < 0.0001:
		return
	for g in db.count():
		produce[g] *= k
		consume[g] *= k
	for w in workshops:
		w["capacity"] *= k
	recompute()


func _district_pop() -> float:
	var d := 0.0
	for x in settlement.get("district", []):
		d += float(x["pop"])
	return d


## Abandoned: nothing is made, used or traded here any more.
func ruin() -> void:
	ruined = true
	people = 0.0
	settlement["population"] = 0
	settlement["ruin"] = true
	for a in [stock, produce, consume, desired, ref, incoming]:
		a.fill(0.0)
	workshops.clear()
	gold = 0.0
	income = 0.0


func daily() -> void:
	if ruined:
		return
	# make, less when the stores are already overflowing
	for g in db.count():
		if produce[g] > 0.0:
			stock[g] += produce[g] * supply_factor(fill(g))
	made_today.fill(0.0)
	for w in workshops:
		_run_workshop(w)
	# eat and use, rationing as stocks run low
	var food_need := 0.0
	var food_got := 0.0
	for g in db.count():
		var want := consume[g]
		if want <= 0.0:
			continue
		var got := minf(want * use_factor(fill(g)), stock[g])
		stock[g] -= got
		if db.is_food[g] == 1:
			food_need += want
			food_got += minf(got, want)
	food_filled = food_got / food_need if food_need > 0.0 else 1.0
	# spoil (the reserve is kept with care and doesn't), and don't hoard forever
	for g in db.count():
		var keep := desired[g] * RESERVE
		var s := stock[g] - maxf(0.0, stock[g] - keep) * db.decay[g]
		var cap := maxf(maxf(desired[g] * 3.0, ref[g] * 2.0), (produce[g] + made_today[g]) * STOCK_CAP_DAYS)
		stock[g] = minf(s, maxf(cap, 5.0))
	# the people's work and taxes
	gold = minf(gold + income, income * GOLD_DAYS)


func _run_workshop(w: Dictionary) -> void:
	var rec: Dictionary = db.recipes[w["recipe"]]
	var out_g: int = rec["output"]
	# workshops slow down when their goods pile up, like any producer
	var cap: float = w["capacity"] * supply_factor(fill(out_g))
	if cap <= 0.0:
		return
	for v in rec["variants"]:
		# how much output the stock allows, keeping the reserve of each input
		var possible := cap
		for inp in v["inputs"]:
			var spare := stock[inp[0]] - desired[inp[0]] * RESERVE
			possible = minf(possible, maxf(0.0, spare) / inp[1])
		if possible < cap * 0.05:
			continue
		for inp in v["inputs"]:
			stock[inp[0]] -= inp[1] * possible
		var out := possible * float(v["yield"])
		stock[out_g] += out
		made_today[out_g] += out
		return

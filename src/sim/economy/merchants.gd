class_name Merchants
extends RefCounted
## The merchants of one settlement (rules in data/economy/merchants.json): which exist, what
## they have in stock, their prices. The goods market itself is the settlement's Market:
## it sells what it has in stock and buys only what its people or workshops use.

const PATH := "res://data/economy/merchants.json"

static var _rules := {}

var market: Market
var units: UnitDB
var kinds: Array[String] = [] # merchants present
var stock := {} # merchant kind -> {item id: count}
var _last_restock := -1000


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _rules


func setup(m: Market, u: UnitDB) -> void:
	market = m
	units = u
	var db := market.db
	for k in rules()["kinds"]:
		var r: Dictionary = rules()["kinds"][k]
		var present := false
		if r.has("workshop"):
			for w in market.workshops:
				if db.recipes[w["recipe"]]["id"] == r["workshop"]:
					present = true
		else:
			var g: int = db.index[r["good"]]
			present = market.produce[g] > 0.0 or market.stock[g] >= 1.0
		if present:
			kinds.append(k)


func has_any() -> bool:
	return not kinds.is_empty()


func name_of(kind: String) -> String:
	return rules()["kinds"][kind]["name"]


## Material tiers this settlement's smiths can work.
func materials() -> Array[int]:
	var out: Array[int] = [0]
	var mats: Dictionary = rules()["materials"]
	for t in mats:
		var ok := true
		for good in mats[t]:
			var g: int = market.db.index[good]
			if market.produce[g] <= 0.0 and market.stock[g] < 1.0:
				ok = false
		if ok:
			out.append(int(t))
	return out


## Fresh stock every few days.
func restock(day: int, rng: RandomNumberGenerator) -> void:
	if day - _last_restock < int(rules()["restock_days"]):
		return
	_last_restock = day
	stock.clear()
	var mats := materials()
	var qw: Array = rules()["quality_weights"]
	var sz: Array = rules()["stock"]
	for k in kinds:
		var s := {}
		var sells: Array = rules()["kinds"][k]["sells"]
		for i in rng.randi_range(int(sz[0]), int(sz[1])):
			var what: String = sells[rng.randi() % sells.size()]
			var id: String
			if what == "horse":
				continue # horses come from the market's own herd: see below
			elif what == "clothes":
				id = UnitDB.clothes(_weighted(rng, qw))
			elif what == "shield":
				id = units.shield()
			else:
				var form := units.weapon_form(what) if what in UnitDB.WEAPONS else "armour"
				id = UnitDB.item_key(what, form, mats[rng.randi() % mats.size()], _weighted(rng, qw))
			s[id] = int(s.get(id, 0)) + 1
		if "horse" in sells:
			# as many as the market has, in mixed qualities
			var herd := mini(int(market.stock[market.db.index["horses"]]), int(sz[1]))
			for i in herd:
				var h := UnitDB.horse(_weighted(rng, qw))
				s[h] = int(s.get(h, 0)) + 1
		stock[k] = s


func _weighted(rng: RandomNumberGenerator, w: Array) -> int:
	var total := 0.0
	for x in w:
		total += float(x)
	var r := rng.randf() * total
	for i in w.size():
		r -= float(w[i])
		if r <= 0.0:
			return i
	return 0


## Which merchant here deals in this item, or "".
func dealer_for(id: String) -> String:
	var kind := units.item_kind(id)
	if UnitDB.is_horse(id):
		kind = "horse"
	elif UnitDB.is_clothes(id):
		kind = "clothes"
	elif id == units.shield():
		kind = "shield"
	for k in kinds:
		if kind in rules()["kinds"][k]["sells"]:
			return k
	return ""


## What the merchant asks for one: the item's price times how dear its good is here.
func price(id: String) -> float:
	var k := dealer_for(id)
	var base := float(units.item_info(id).get("price", 0.0))
	if k == "":
		return base
	var g: int = market.db.index[rules()["kinds"][k]["good"]]
	return roundf(base * market.price(g) / market.db.base_price[g])


## What he pays for one; 0 if nobody here deals in it.
func buy_price(id: String) -> float:
	if dealer_for(id) == "":
		return 0.0
	return roundf(price(id) * float(rules()["buy_share"]))


## The group buys one item. Returns false if it can't.
func sell_item(g: Group, id: String) -> bool:
	var k := dealer_for(id)
	if k == "" or int(stock.get(k, {}).get(id, 0)) <= 0:
		return false
	var p := price(id)
	if g.gold < p:
		return false
	g.gold -= p
	stock[k][id] = int(stock[k][id]) - 1
	if int(stock[k][id]) <= 0:
		stock[k].erase(id)
	g.add_item(id, 1)
	if UnitDB.is_horse(id):
		market.stock[_horses()] = maxf(0.0, market.stock[_horses()] - 1.0) # one fewer in the herd
	return true


func _horses() -> int:
	return market.db.index["horses"]


## The group sells one item from its inventory. Returns false if nobody takes it.
func buy_item(g: Group, id: String) -> bool:
	var k := dealer_for(id)
	var p := buy_price(id)
	if k == "" or int(g.items.get(id, 0)) <= 0:
		return false
	g.add_item(id, -1)
	g.gold += p
	stock[k][id] = int(stock.get(k, {}).get(id, 0)) + 1
	if UnitDB.is_horse(id):
		market.stock[_horses()] += 1.0
	return true


# --- goods ---------------------------------------------------------------------------

## Goods this market sells (it has some) and buys (its people or workshops use them).
## Horses are not sold as goods to players: the horse dealer sells them one by one, out of the
## same herd the caravans trade.
func sells_good(gi: int) -> bool:
	return market.stock[gi] >= 1.0 and gi != _horses() and market.db.goods[gi]["cat"] != "labour"


func buys_good(gi: int) -> bool:
	return market.desired[gi] > 0.0 and gi != _horses() and market.db.goods[gi]["cat"] != "labour"


func _women() -> int:
	return market.db.index["slave_women"]


## Slaves for sale here: women from the slave_women stock, men from the slaves stock.
func slaves_for_sale(female: bool) -> int:
	return int(market.stock[_women() if female else _slaves()])


func buys_women() -> bool:
	return market.desired[_women()] > 0.0


## The going price for a young slave of a gender here.
func slave_going_price(female: bool) -> float:
	return price_of_slave(Slaves.make(female, 20, market.culture))


## A slave's price here: the market's price for slave women (or men), for age, and for what
## the clan's gender law makes of that gender (women dear where women are property, men
## where men are).
func price_of_slave(s: Dictionary) -> float:
	var good := _women() if s["female"] else _slaves()
	var law := Gender.law(market.settlement.get("clan", ""))
	return roundf(market.price(good) * Slaves.price_factor(int(s["age"])) * Gender.slave_price(law, s["female"]))


## Does this market buy this slave?
func buys_slave(s: Dictionary) -> bool:
	return buys_women() if s["female"] else buys_slaves()


## The group buys one slave of a gender, if it has the silver and the room.
func buy_slave(g: Group, rng: RandomNumberGenerator, female := true) -> bool:
	if slaves_for_sale(female) < 1 or g.captive_room() < 1:
		return false
	var s := Slaves.bought(rng, market.culture, female)
	var p := price_of_slave(s)
	if g.gold < p:
		return false
	market.stock[_women() if female else _slaves()] -= 1.0
	g.gold -= p
	g.slaves.append(s)
	return true


## The group sells its slave number `i`.
func sell_slave(g: Group, i: int) -> bool:
	if i < 0 or i >= g.slaves.size() or not buys_slave(g.slaves[i]):
		return false
	var s: Dictionary = g.slaves[i]
	g.gold += price_of_slave(s)
	market.stock[_women() if s["female"] else _slaves()] += 1.0
	g.slaves.remove_at(i)
	return true


func _slaves() -> int:
	return market.db.index["slaves"]


## Does this market take prisoners, as slaves?
func buys_slaves() -> bool:
	return market.desired[_slaves()] > 0.0


func slave_price() -> float:
	return roundf(market.price(_slaves()))


## Sells up to `n` of the group's prisoners as slaves, at the market's price, as its silver
## allows. Returns how many were sold.
func sell_prisoners(g: Group, n: int) -> int:
	if not buys_slaves():
		return 0
	var sold := 0
	for k in g.prisoners.keys():
		while sold < n and int(g.prisoners.get(k, 0)) > 0:
			var r := market.buy_from_trader(_slaves(), 1.0, 0.0)
			if r[0] < 1.0:
				return sold
			g.gold += r[1]
			g.prisoners[k] = int(g.prisoners[k]) - 1
			if int(g.prisoners[k]) <= 0:
				g.prisoners.erase(k)
			sold += 1
	return sold


## The group buys `qty` of a good, as far as its silver and room allow. Returns units bought.
func buy_good(g: Group, gi: int, qty: float) -> float:
	var room := (g.capacity - g.cargo_weight(market.db)) / maxf(market.db.weight[gi], 0.01)
	qty = minf(qty, room)
	if qty <= 0.0:
		return 0.0
	var r := market.sell_to_trader(gi, qty, INF, g.gold)
	g.gold -= r[1]
	if r[0] > 0.0:
		g.basis[gi] = (g.basis[gi] * g.cargo[gi] + r[1]) / (g.cargo[gi] + r[0])
	g.cargo[gi] += r[0]
	return r[0]


## The group sells `qty` of a good it carries. Returns units sold.
func sell_good(g: Group, gi: int, qty: float) -> float:
	if not buys_good(gi):
		return 0.0
	qty = minf(qty, g.cargo[gi])
	var r := market.buy_from_trader(gi, qty, 0.0)
	g.cargo[gi] -= r[0]
	g.gold += r[1]
	return r[0]

class_name Upkeep
extends RefCounted
## A band's day (rules in data/units/upkeep.json): everyone eats, prisoners and slaves
## included; morale moves toward a target set by leadership, the food (how much, how varied,
## how fine), pay, slaves, battles and crowding; low morale slows the march and makes men
## desert. (The bad nights and risings of a miserable camp are events: data/events/camp.json.)
## Returns what happened, as lines.

const PATH := "res://data/units/upkeep.json"

static var _rules := {}


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _rules


## Mouths to feed: every man, wounded or not, the heroes, the household, the prisoners and
## the slaves.
static func mouths(g: Group) -> int:
	return g.troop_count() + g.heroes.size() + g.household.size() + g.prisoner_count() + g.slaves


static func is_food(db: EconomyDB, gi: int) -> bool:
	return db.goods[gi]["cat"] in rules()["food_cats"]


## Units of food carried, and how many days it lasts.
static func food_carried(g: Group, db: EconomyDB) -> float:
	var t := 0.0
	for gi in g.cargo.size():
		if is_food(db, gi):
			t += g.cargo[gi]
	return t


static func days_of_food(g: Group, db: EconomyDB) -> float:
	var need := mouths(g) * float(rules()["ration"])
	return food_carried(g, db) / need if need > 0.0 else INF


## How a band's morale changes how it fights, from Battle's point of view.
static func battle_factor(g: Group) -> float:
	return battle_factor_at(g.morale)


static func battle_factor_at(morale: float) -> float:
	var b: Dictionary = rules()["battle"]
	return float(b["low"]) + float(b["span"]) * morale / 100.0


## How fast a band marches for its morale.
static func speed_factor(g: Group) -> float:
	var s: Dictionary = rules()["slow"]
	var f := 1.0
	if g.morale < float(s["below"]):
		f = lerpf(float(s["speed_at_zero"]), 1.0, g.morale / float(s["below"]))
	if g.slow_days > 0:
		f *= 0.8
	return f


## The pay level nearest a rate: {rate, name, morale}.
static func pay_level(rate: float) -> Dictionary:
	var best: Dictionary = rules()["pay"]["levels"][0]
	for l in rules()["pay"]["levels"]:
		if absf(float(l["rate"]) - rate) < absf(float(best["rate"]) - rate):
			best = l
	return best


## A battle remembered: won or lost.
static func after_battle(g: Group, won: bool) -> void:
	var m: Dictionary = rules()["morale"]
	g.morale_memory += float(m["battle_won"] if won else m["battle_lost"])
	g.victories = g.victories + 1 if won else 0


static func day(g: Group, db: EconomyDB, units: UnitDB, rng: RandomNumberGenerator) -> Array[String]:
	var r := rules()
	var m: Dictionary = r["morale"]
	var news: Array[String] = []
	if g.slow_days > 0:
		g.slow_days -= 1

	# --- eating -------------------------------------------------------------------------
	var need := mouths(g) * float(r["ration"])
	var have := food_carried(g, db)
	var kinds := 0
	var value := 0.0
	var eaten := 0.0
	if have > 0.0 and need > 0.0:
		var share := minf(1.0, need / have)
		for gi in g.cargo.size():
			if not is_food(db, gi) or g.cargo[gi] <= 0.0:
				continue
			var e := g.cargo[gi] * share
			g.cargo[gi] -= e
			eaten += e
			value += e * float(db.base_price[gi])
			kinds += 1
	var fed := need <= 0.0 or eaten >= need * 0.999
	if not fed:
		news.append("There is not enough food: the men go hungry." if eaten > 0.0 else "There is no food left: the men go hungry.")

	# --- morale target -------------------------------------------------------------------
	var why := {}
	why["base"] = float(m["base"])
	why["leadership"] = float(m["per_leadership"]) * g.party_skill("leadership")
	if fed and eaten > 0.0:
		why["variety"] = float(m["per_kind"]) * (mini(kinds, int(m["kinds_max"])) - 1)
		var grain := float(db.base_price[db.index["grain"]])
		why["fine food"] = clampf(float(m["per_price"]) * (value / eaten / grain - 1.0), 0.0, float(m["price_max"]))
	if not fed:
		why["hunger"] = float(m["hungry"])
	if g.gold < 0.0:
		why["unpaid"] = float(m["unpaid"])
	var over := g.troop_count() + g.heroes.size() - g.size_limit(db)
	if over > 0:
		why["too many men"] = float(m["over_limit_per_man"]) * over
	var pay := pay_level(g.pay_rate)
	if float(pay["morale"]) != 0.0:
		why[pay["name"]] = float(pay["morale"])
	var owned := g.slaves + g.owned_here() # slave women of the band and owned people travelling with it
	if owned > 0:
		var sl: Dictionary = r["slaves"]
		why["slaves"] = minf(float(sl["max"]), float(sl["per_slave_share"]) * owned / maxf(1.0, g.fit_count()))
	if absf(g.morale_memory) >= 0.5:
		why["recent battles"] = g.morale_memory
	g.morale_memory *= float(m["battle_memory_days"])
	var target := 0.0
	for k in why:
		target += float(why[k])
	target = clampf(target, 0.0, 100.0)
	g.morale_why = why
	g.morale_target = target
	g.morale = clampf(g.morale + (target - g.morale) * float(m["drift"]), 0.0, 100.0)

	# --- consequences --------------------------------------------------------------------
	var de: Dictionary = r["desertion"]
	if g.morale < float(de["below"]):
		var p := (float(de["below"]) - g.morale) * float(de["per_point"])
		var gone := 0
		for k in g.troops.keys():
			var n := _chance_count(g.fit(k), p, rng)
			if n > 0:
				_desert(g, units, k, n)
				gone += n
		if gone > 0:
			news.append("%d men desert in the night, taking their arms." % gone)

	return news


## Deserters leave with their weapon and armour.
static func _desert(g: Group, units: UnitDB, k: String, n: int) -> void:
	var before := g.items.duplicate()
	g.remove_men(units, k, n)
	var took := {"weapon": n, "armour": n}
	for id in g.items.keys():
		var extra := int(g.items[id]) - int(before.get(id, 0))
		var slot := "weapon" if units.item_kind(id) in UnitDB.WEAPONS else ("armour" if units.item_kind(id) in UnitDB.ARMOUR else "")
		if extra > 0 and slot != "" and int(took[slot]) > 0:
			var t := mini(extra, int(took[slot]))
			g.add_item(id, -t)
			took[slot] = int(took[slot]) - t


static func _chance_count(n: int, p: float, rng: RandomNumberGenerator) -> int:
	var c := 0
	for i in n:
		if rng.randf() < p:
			c += 1
	return c

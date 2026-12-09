class_name MarketPanel
extends PanelBase
## Trading in a settlement: its merchants (weaponsmith, armourer, horse dealer, where there
## are any), what they sell and what they would give for your spare equipment; and the goods
## market, which sells what it has and buys only what its people or workshops use.

var sim: WorldSim
var me: Group
var settlement := {}


func panel_size() -> Vector2:
	return Vector2(1000, 600)


func open(p_sim: WorldSim, p_me: Group, s: Dictionary) -> void:
	sim = p_sim
	me = p_me
	settlement = s
	refresh()
	visible = true


func refresh() -> void:
	clear()
	var mer := sim.merchants_of(settlement["id"])
	var units := sim.units
	title("Market of %s" % settlement["name"])
	_body.add_child(label("Your silver %d   ·   cargo %d of %d" % [me.gold, me.cargo_weight(sim.db), me.capacity], MUTED, 14))

	if mer.kinds.is_empty():
		_body.add_child(label("No smith, armourer or horse dealer here.", MUTED, 14))
	for k in mer.kinds:
		_body.add_child(label(mer.name_of(k), TEXT, 18))
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 16)
		var have: Dictionary = mer.stock.get(k, {})
		if have.is_empty():
			flow.add_child(label("Sold out.", MUTED, 14))
		var ids := have.keys()
		ids.sort_custom(func(a: String, b: String) -> bool: return units.item_power(a) > units.item_power(b))
		for id in ids:
			var p := mer.price(id)
			var chip := ItemChip.make(units, id, int(have[id]), "Buy %d" % p, func() -> void:
				mer.sell_item(me, id)
				changed.emit()
				refresh())
			chip.get_child(chip.get_child_count() - 1).disabled = me.gold < p
			flow.add_child(chip)
		_body.add_child(flow)

	# selling spare equipment
	var sellable := me.items.keys().filter(func(id: String) -> bool: return mer.buy_price(id) > 0.0)
	_body.add_child(label("Sell your spare equipment", TEXT, 18))
	if sellable.is_empty():
		_body.add_child(label("Nobody here wants what you have spare.", MUTED, 14))
	else:
		var flow2 := HFlowContainer.new()
		flow2.add_theme_constant_override("h_separation", 16)
		for id in sellable:
			flow2.add_child(ItemChip.make(units, id, int(me.items[id]), "Sell %d" % mer.buy_price(id), func() -> void:
				mer.buy_item(me, id)
				changed.emit()
				refresh()))
		_body.add_child(flow2)

	# prisoners, sold as slaves where they are wanted
	if me.prisoner_count() > 0:
		_body.add_child(label("Prisoners", TEXT, 18))
		if mer.buys_slaves():
			var h := HBoxContainer.new()
			h.add_child(label("You have %d. The market buys them as slaves at about %d each.   " % [me.prisoner_count(), mer.slave_price()], TEXT, 14))
			h.add_child(button("Sell 1", func() -> void:
				mer.sell_prisoners(me, 1)
				changed.emit()
				refresh()))
			h.add_child(button("Sell all", func() -> void:
				mer.sell_prisoners(me, me.prisoner_count())
				changed.emit()
				refresh()))
			_body.add_child(h)
		else:
			_body.add_child(label("Nobody here buys slaves.", MUTED, 14))

	# slaves for the band
	if mer.slaves_for_sale(true) + mer.slaves_for_sale(false) > 0 or not me.slaves.is_empty():
		_body.add_child(label("Slave market   (room for %d more captives)" % me.captive_room(), TEXT, 18))
		var sh := HBoxContainer.new()
		for female in [true, false]:
			var n := mer.slaves_for_sale(female)
			if n <= 0:
				continue
			var price := mer.slave_going_price(female)
			sh.add_child(label("%d %s, about %d each   " % [n, "women" if female else "men", price], TEXT, 14))
			sh.add_child(button("Buy 1", func() -> void:
				mer.buy_slave(me, sim.rng, female)
				changed.emit()
				refresh(), me.captive_room() > 0 and me.gold >= price))
		_body.add_child(sh)
		var flow := HFlowContainer.new()
		for i in me.slaves.size():
			var s: Dictionary = me.slaves[i]
			var who := "%s, %d (%s)" % ["woman" if s["female"] else "man", s["age"], sim.units.rules["cultures"].get(s["culture"], {}).get("adjective", s["culture"])]
			flow.add_child(button("Sell %s: %d" % [who, mer.price_of_slave(s)], func() -> void:
				mer.sell_slave(me, i)
				changed.emit()
				refresh(), mer.buys_slave(s)))
		_body.add_child(flow)

	# goods
	_body.add_child(label("Goods", TEXT, 18))
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 14)
	_body.add_child(grid)
	for t in ["Good", "Price", "Here", "You have", "", ""]:
		grid.add_child(label(t, MUTED, 13))
	var db := sim.db
	for gi in db.count():
		var sells := mer.sells_good(gi)
		var buys := mer.buys_good(gi)
		var carry := me.cargo[gi] if gi < me.cargo.size() else 0.0
		if not sells and not (buys and carry >= 1.0):
			continue
		grid.add_child(label(db.goods[gi]["name"], TEXT, 14))
		grid.add_child(label("%d" % mer.market.price(gi), TEXT, 14))
		grid.add_child(label("%d" % mer.market.stock[gi], MUTED, 14))
		grid.add_child(label("%d" % carry, MUTED, 14))
		var b := HBoxContainer.new()
		b.add_child(button("Buy 1", func() -> void: _goods(mer, gi, 1.0), sells))
		b.add_child(button("Buy 10", func() -> void: _goods(mer, gi, 10.0), sells))
		grid.add_child(b)
		var sb := HBoxContainer.new()
		sb.add_child(button("Sell 1", func() -> void: _goods(mer, gi, -1.0), buys and carry >= 1.0))
		sb.add_child(button("Sell all", func() -> void: _goods(mer, gi, -carry), buys and carry >= 1.0))
		if not buys:
			sb.add_child(label("not wanted here", MUTED, 12))
		grid.add_child(sb)


func _goods(mer: Merchants, gi: int, qty: float) -> void:
	if qty > 0.0:
		mer.buy_good(me, gi, qty)
	else:
		mer.sell_good(me, gi, -qty)
	changed.emit()
	refresh()

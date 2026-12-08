class_name LootPanel
extends PanelBase
## After a won battle: what the beaten leave behind, to take piece by piece or all at once.

var sim: WorldSim
var me: Group
var them: Group
var offer := {}


func open(p_sim: WorldSim, p_me: Group, p_them: Group, p_offer: Dictionary) -> void:
	sim = p_sim
	me = p_me
	them = p_them
	offer = p_offer
	refresh()
	visible = true


func refresh() -> void:
	clear()
	title("Spoils of %s" % them.name, "Done")
	var units := sim.units
	var row := HBoxContainer.new()
	row.add_child(button("Take everything", func() -> void: _take(offer)))
	row.add_child(label("   your silver %d   ·   cargo %d of %d" % [me.gold, me.cargo_weight(sim.db), me.capacity], MUTED, 14))
	_body.add_child(row)
	if offer["silver"] > 0.0:
		_body.add_child(_line("%d silver" % offer["silver"], func() -> void: _take({"silver": offer["silver"]})))
	if not offer["items"].is_empty():
		_body.add_child(label("Equipment", TEXT, 17))
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 14)
		for id in offer["items"]:
			var n: int = offer["items"][id]
			flow.add_child(ItemChip.make(units, id, n, "Take", func() -> void: _take({"items": {id: n}})))
		_body.add_child(flow)
	if not offer["cargo"].is_empty():
		_body.add_child(label("Cargo", TEXT, 17))
		for gi in offer["cargo"]:
			var q: float = offer["cargo"][gi]
			_body.add_child(_line("%d %s" % [q, sim.db.goods[gi]["name"]], func() -> void: _take({"cargo": {gi: q}})))
	if offer["silver"] <= 0.0 and offer["items"].is_empty() and offer["cargo"].is_empty():
		_body.add_child(label("Nothing left worth taking.", MUTED, 14))


func _line(text: String, action: Callable) -> HBoxContainer:
	var h := HBoxContainer.new()
	var l := label(text, TEXT, 14)
	l.custom_minimum_size.x = 260
	h.add_child(l)
	h.add_child(button("Take", action))
	return h


## Takes part of the offer and removes what was taken from it.
func _take(part: Dictionary) -> void:
	var got := sim.take_loot(me, them, part)
	for id in got["items"]:
		offer["items"][id] = int(offer["items"][id]) - int(got["items"][id])
		if int(offer["items"][id]) <= 0:
			offer["items"].erase(id)
	offer["silver"] = maxf(0.0, offer["silver"] - got["silver"])
	for gi in got["cargo"]:
		offer["cargo"][gi] = float(offer["cargo"][gi]) - float(got["cargo"][gi])
		if offer["cargo"][gi] < 1.0:
			offer["cargo"].erase(gi)
	changed.emit()
	refresh()

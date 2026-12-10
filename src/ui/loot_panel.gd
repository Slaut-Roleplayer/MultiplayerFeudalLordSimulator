class_name LootPanel
extends PanelBase
## After a won battle: what the beaten leave behind, to take piece by piece or all at once.

var sim: WorldSim
var me: Group
var them: Group
var offer := {}
var _done := {} # what was already done to the settlement after this battle
var _said := ""


func open(p_sim: WorldSim, p_me: Group, p_them: Group, p_offer: Dictionary) -> void:
	sim = p_sim
	me = p_me
	them = p_them
	offer = p_offer
	_done = {}
	_said = ""
	refresh()
	visible = true


func refresh() -> void:
	clear()
	title("Spoils of %s" % them.name, "Done")
	offer["items"] = them.items.duplicate() # taking prisoners leaves their equipment here too
	var units := sim.units
	var row := HBoxContainer.new()
	row.add_child(button("Take everything", func() -> void: _take(offer.duplicate(true))))
	row.add_child(label("   your silver %d   ·   cargo %d of %d" % [me.gold, me.cargo_weight(sim.db), me.capacity], MUTED, 14))
	_body.add_child(row)
	_village()
	var caps: Dictionary = offer.get("prisoners", {})
	if not caps.is_empty():
		var n := 0
		for k in caps:
			n += int(caps[k])
		_body.add_child(label("Prisoners: their wounded can't get away", TEXT, 17))
		var room := me.captive_room()
		var h := HBoxContainer.new()
		var l := label("%d wounded men (you can keep %d more)" % [n, room], TEXT, 14)
		l.custom_minimum_size.x = 260
		h.add_child(l)
		h.add_child(button("Take them prisoner", func() -> void: _take({"prisoners": caps}), room > 0))
		_body.add_child(h)
	var held := int(offer.get("slaves", 0))
	if held > 0:
		_body.add_child(label("Captives: the people they held", TEXT, 17))
		var room2 := me.captive_room()
		var h2 := HBoxContainer.new()
		var l2 := label("%d people (you can keep %d more)" % [held, room2], TEXT, 14)
		l2.custom_minimum_size.x = 260
		h2.add_child(l2)
		h2.add_child(button("Take them with you", func() -> void: _take({"slaves": held}), room2 > 0))
		_body.add_child(h2)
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
	if offer["silver"] <= 0.0 and offer["items"].is_empty() and offer["cargo"].is_empty() and caps.is_empty() and held <= 0:
		_body.add_child(label("Nothing left worth taking.", MUTED, 14))


## A beaten garrison or militia: its settlement lies open.
func _village() -> void:
	if them.kind != "garrison" or not sim.slot_of.has(them.home):
		return
	var m := sim.market_of(them.home)
	if m.ruined:
		return
	_body.add_child(label("%s lies open: %d people, prosperity %d" % [m.settlement["name"], m.people, m.prosperity], TEXT, 17))
	var h := HBoxContainer.new()
	var hero := me.leader()
	for a in Hostile.ACTIONS:
		var ok := not _done.has(a)
		if a == "enslave":
			ok = ok and me.captive_room() > 0
		if a == "conquer":
			ok = ok and int(m.settlement.get("lord", 0)) != hero.id
		var label_text: String = {"ransack": "Ransack", "exterminate": "Exterminate", "enslave": "Enslave (room for %d)" % me.captive_room(), "conquer": "Conquer"}[a]
		h.add_child(button(label_text, func() -> void:
			_said = Hostile.act(sim, a, m, me, hero, true)
			_done[a] = true
			changed.emit()
			refresh(), ok))
	_body.add_child(h)
	if _said != "":
		_body.add_child(label(_said, MUTED, 14))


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
	for k in got.get("prisoners", {}):
		offer["prisoners"][k] = int(offer["prisoners"][k]) - int(got["prisoners"][k])
		if int(offer["prisoners"][k]) <= 0:
			offer["prisoners"].erase(k)
	offer["slaves"] = maxi(0, int(offer.get("slaves", 0)) - int(got.get("slaves", 0)))
	for gi in got["cargo"]:
		offer["cargo"][gi] = float(offer["cargo"][gi]) - float(got["cargo"][gi])
		if offer["cargo"][gi] < 1.0:
			offer["cargo"].erase(gi)
	changed.emit()
	refresh()

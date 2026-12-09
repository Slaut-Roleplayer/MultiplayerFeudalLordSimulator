class_name PartyPanel
extends PanelContainer
## A group's roll: its heroes; its soldiers, each stack with what it uses, its strength, wage
## and progress to the next rank, and what can be given to it (weapons and armour from the
## inventory, shields, horses); a button to hand everything out again; the spare inventory.

signal changed

const PANEL := Color(0.16, 0.14, 0.12, 0.97)
const TEXT := Color("efe3c8")
const MUTED := Color("a99a80")
const GOOD := Color("e0b850")

var group: Group
var units: UnitDB
var db: EconomyDB
var journal: Array[String] = []
var _body: VBoxContainer


func _init() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(14)
	add_theme_stylebox_override("panel", sb)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(1180, 560)
	add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 4)
	scroll.add_child(_body)


func show_group(g: Group, u: UnitDB, p_db: EconomyDB = null, p_journal: Array[String] = []) -> void:
	group = g
	units = u
	db = p_db
	journal = p_journal
	refresh()


func refresh() -> void:
	for c in _body.get_children():
		c.queue_free()
	if group == null:
		return
	var head := HBoxContainer.new()
	head.add_child(_label(group.name, TEXT, 21))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var close := Button.new()
	close.text = "Close (P)"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func() -> void: visible = false)
	head.add_child(close)
	_body.add_child(head)
	var limit := group.size_limit(db)
	var men := group.troop_count() + group.heroes.size()
	if group.wounded_count() > 0:
		_body.add_child(_label("%d wounded, healing" % group.wounded_count(), MUTED, 14))
	_body.add_child(_label("%d of %d men   ·   wages %.1f silver a day   ·   strength %d   ·   map speed %d%%   ·   silver %d" % [
		men, limit, group.wages(units), group.strength(units), roundi(group.troop_speed(units) * 100.0), group.gold],
		GOOD if men > limit else MUTED, 14))

	if db != null:
		_body.add_child(_label("Morale", TEXT, 17))
		var mrow := HBoxContainer.new()
		var bar := ProgressBar.new()
		bar.max_value = 100.0
		bar.value = group.morale
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(220, 14)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var fill := StyleBoxFlat.new()
		fill.bg_color = GOOD if group.morale >= 45.0 else Color("d0705a")
		bar.add_theme_stylebox_override("fill", fill)
		mrow.add_child(bar)
		var parts := PackedStringArray()
		for k in group.morale_why:
			parts.append("%s %+d" % [k, roundi(group.morale_why[k])])
		mrow.add_child(_label("  %d, heading for %d%s" % [roundi(group.morale), roundi(group.morale_target), "" if parts.is_empty() else "   (%s)" % ", ".join(parts)], MUTED, 13))
		_body.add_child(mrow)
		var food := PackedStringArray()
		for gi in group.cargo.size():
			if Upkeep.is_food(db, gi) and group.cargo[gi] >= 0.05:
				food.append("%.1f %s" % [group.cargo[gi], db.goods[gi]["name"]])
		var days := Upkeep.days_of_food(group, db)
		var fl := _label("Food: %s days for %d mouths — %s" % ["%.1f" % days if days != INF else "∞", Upkeep.mouths(group),
			", ".join(food) if not food.is_empty() else "nothing"], TEXT if days >= 3.0 else Color("d0705a"), 14)
		fl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_body.add_child(fl)
		_body.add_child(_label("Buy food in villages and towns (Market). More kinds, and finer ones, lift the men's spirits.", MUTED, 12))
		var prow := HBoxContainer.new()
		prow.add_child(_label("Pay:  ", TEXT, 14))
		var pay := OptionButton.new()
		pay.focus_mode = Control.FOCUS_NONE
		var levels: Array = Upkeep.rules()["pay"]["levels"]
		for i in levels.size():
			var l: Dictionary = levels[i]
			pay.add_item("%s (morale %+d)" % [l["name"], int(l["morale"])])
			if absf(float(l["rate"]) - group.pay_rate) < 0.01:
				pay.select(i)
		pay.item_selected.connect(func(i: int) -> void:
			group.pay_rate = float(levels[i]["rate"])
			changed.emit()
			refresh())
		prow.add_child(pay)
		prow.add_child(_label("   wages %.1f silver a day" % group.wages(units), MUTED, 13))
		_body.add_child(prow)

	_body.add_child(_label("Heroes", TEXT, 17))
	for h in group.heroes:
		_body.add_child(_label("%s — level %d, %d/%d hit points" % [h.name, h.level, h.hp, h.max_hp()], TEXT, 14))

	var sh := HBoxContainer.new()
	sh.add_child(_label("Soldiers", TEXT, 17))
	sh.add_child(_button("Equip all (best to the highest ranks)", func() -> void: group.equip_all(units)))
	_body.add_child(sh)
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 14)
	_body.add_child(grid)
	for t in ["", "Soldier", "Strength", "Wage", "To next rank", "Uses", ""]:
		grid.add_child(_label(t, MUTED, 13))
	var keys := group.troops.keys()
	keys.sort_custom(func(a: String, b: String) -> bool:
		var ua := units.unit(a)
		var ub := units.unit(b)
		if ua["type"] != ub["type"]:
			return ua["type"] < ub["type"]
		if ua["rank"] != ub["rank"]:
			return ua["rank"] > ub["rank"]
		return a < b)
	var spare := group.items
	for k in keys:
		var n := int(group.troops[k])
		var u := units.unit(k)
		var hurt := int(group.wounded.get(k, 0))
		grid.add_child(_label(str(n) if hurt == 0 else "%d (%d wounded)" % [n, hurt], TEXT, 14))
		var nl := _label(units.name(k, n > 1), TEXT, 14)
		nl.custom_minimum_size.x = 230
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		grid.add_child(nl)
		grid.add_child(_label("%.0f" % group.stack_strength(units, k), TEXT, 14))
		grid.add_child(_label("%.1f" % units.wage(k), TEXT, 14))
		var step := units.xp_to_next(u["rank"])
		grid.add_child(_label("—" if step == INF else "%d%%" % roundi(100.0 * float(group.troop_xp.get(k, 0.0)) / (step * n)), MUTED, 14))
		var use := group.stack_use(units, k)
		var uses := HFlowContainer.new()
		uses.custom_minimum_size.x = 300
		for slot in ["weapon", "armour", "shield", "mount"]:
			var got := 0
			for id in use[slot]:
				uses.add_child(ItemChip.make(units, id, int(use[slot][id])))
				got += int(use[slot][id])
			if got < n and slot in ["weapon", "armour"]:
				uses.add_child(_label("%d without %s" % [n - got, slot], MUTED, 13))
		grid.add_child(uses)
		# what can be done for this stack
		var acts := HBoxContainer.new()
		var give := OptionButton.new()
		give.focus_mode = Control.FOCUS_NONE
		give.add_theme_font_size_override("font_size", 13)
		var choices: Array[String] = []
		for id in spare:
			if units.slot_for(k, id) in ["weapon", "armour"]:
				choices.append(id)
		choices.sort_custom(func(a: String, b: String) -> bool: return units.item_power(a) > units.item_power(b))
		for id in choices:
			give.add_item("%d %s" % [spare[id], units.item_name(id)])
		if choices.is_empty():
			give.add_item("nothing to give")
			give.disabled = true
		acts.add_child(give)
		acts.add_child(_button("Give", func() -> void:
			if not choices.is_empty():
				group.give(units, k, choices[give.selected], n), not choices.is_empty()))
		if u["shield"]:
			acts.add_child(_button("− shield", func() -> void: group.give_shields(units, k, -1)))
		else:
			acts.add_child(_button("+ shield", func() -> void: group.give_shields(units, k, 1), int(spare.get(units.shield(), 0)) > 0))
		if u["mounted"]:
			acts.add_child(_button("− horse", func() -> void: group.give_horses(units, k, -1)))
		else:
			var spare_horse := false
			for id in spare:
				if UnitDB.is_horse(id):
					spare_horse = true
			acts.add_child(_button("+ horse", func() -> void: group.give_horses(units, k, 1), spare_horse))
		grid.add_child(acts)

	if not group.household.is_empty():
		var names := PackedStringArray()
		for h in group.household:
			names.append(h.name + (" (slave)" if h.slave else ""))
		_body.add_child(_label("With you: " + ", ".join(names), TEXT, 15))
	if not group.slaves.is_empty():
		_body.add_child(_label("Slaves: %s (sharing the captives' room: %d free)" % [Slaves.describe(group), group.captive_room()], TEXT, 15))
	if not group.prisoners.is_empty():
		_body.add_child(_label("Prisoners (%d, room for %d captives in all)" % [group.prisoner_count(), group.prisoner_limit()], TEXT, 17))
		var pr := PackedStringArray()
		for k in group.prisoners:
			var pn := int(group.prisoners[k])
			pr.append("%d %s" % [pn, units.name(k, pn > 1)])
		var pl := _label(", ".join(pr), MUTED, 14)
		pl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_body.add_child(pl)

	if not journal.is_empty():
		_body.add_child(_label("Lately", TEXT, 17))
		for line in journal.slice(maxi(0, journal.size() - 6)):
			_body.add_child(_label(line, MUTED, 13))

	_body.add_child(_label("Inventory", TEXT, 17))
	if spare.is_empty():
		_body.add_child(_label("Nothing spare: everything is in use.", MUTED, 14))
	else:
		var ids := spare.keys()
		ids.sort_custom(func(a: String, b: String) -> bool: return units.item_kind(a) < units.item_kind(b) or (units.item_kind(a) == units.item_kind(b) and units.item_power(a) > units.item_power(b)))
		var flow := HFlowContainer.new()
		for id in ids:
			flow.add_child(ItemChip.make(units, id, int(spare[id])))
		_body.add_child(flow)


func _button(text: String, action: Callable, enabled := true) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.disabled = not enabled
	b.add_theme_font_size_override("font_size", 13)
	b.pressed.connect(func() -> void:
		action.call()
		changed.emit()
		refresh())
	return b


func _label(text: String, color: Color, size_px: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size_px)
	return l

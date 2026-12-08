class_name PartyPanel
extends PanelContainer
## A group's roll: its heroes; its soldiers by type and rank, with what they use, their
## strength, wage and progress to the next rank, and buttons to put them on horses or take
## them off; then the spare equipment in the inventory.

signal changed

const PANEL := Color(0.16, 0.14, 0.12, 0.97)
const TEXT := Color("efe3c8")
const MUTED := Color("a99a80")
const GOOD := Color("e0b850")

var group: Group
var units: UnitDB
var _body: VBoxContainer


func _init() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(14)
	add_theme_stylebox_override("panel", sb)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(900, 520)
	add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 4)
	scroll.add_child(_body)


func show_group(g: Group, u: UnitDB) -> void:
	group = g
	units = u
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
	var limit := group.size_limit()
	var men := group.troop_count() + group.heroes.size()
	_body.add_child(_label("%d of %d men   ·   wages %.1f silver a day   ·   strength %d   ·   map speed %d%%   ·   silver %d" % [
		men, limit, group.wages(units), group.strength(units), roundi(group.troop_speed(units) * 100.0), group.gold],
		GOOD if men > limit else MUTED, 14))

	_body.add_child(_label("Heroes", TEXT, 17))
	for h in group.heroes:
		_body.add_child(_label("%s — level %d, %d/%d hit points" % [h.name, h.level, h.hp, h.max_hp()], TEXT, 14))

	_body.add_child(_label("Soldiers", TEXT, 17))
	var eq := group.equipment(units)
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 16)
	_body.add_child(grid)
	for t in ["", "Soldier", "Strength", "Wage", "To next rank", "Uses", "Horses"]:
		grid.add_child(_label(t, MUTED, 13))
	var keys := group.troops.keys()
	keys.sort_custom(func(a: String, b: String) -> bool:
		var ua := units.unit(a)
		var ub := units.unit(b)
		return ua["type"] < ub["type"] or (ua["type"] == ub["type"] and (ua["mounted"] != ub["mounted"] and ub["mounted"]
			or ua["mounted"] == ub["mounted"] and ua["rank"] > ub["rank"])))
	var spare_horses := int(eq["spare"].get(units.horse(), 0))
	for k in keys:
		var n := int(group.troops[k])
		var u := units.unit(k)
		grid.add_child(_label(str(n), TEXT, 14))
		grid.add_child(_label(units.name(k, n > 1), TEXT, 14))
		grid.add_child(_label("%.0f" % group.stack_strength(units, k, eq["use"][k]), TEXT, 14))
		grid.add_child(_label("%.1f" % units.wage(k), TEXT, 14))
		var step := units.xp_to_next(u["rank"])
		grid.add_child(_label("—" if step == INF else "%d%%" % roundi(100.0 * float(group.troop_xp.get(k, 0.0)) / (step * n)), MUTED, 14))
		var uses := PackedStringArray()
		for slot in ["weapons", "armour"]:
			var got := 0
			for id in eq["use"][k][slot]:
				uses.append("%d %s" % [eq["use"][k][slot][id], units.item_name(id)])
				got += int(eq["use"][k][slot][id])
			if got < n:
				uses.append("%d without %s" % [n - got, "weapon" if slot == "weapons" else "armour"])
		var ul := _label(", ".join(uses), MUTED, 13)
		ul.custom_minimum_size.x = 330
		ul.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		grid.add_child(ul)
		var hb := HBoxContainer.new()
		if u["mounted"]:
			hb.add_child(_button("− horse", func() -> void: group.give_horses(units, k, -1)))
		else:
			hb.add_child(_button("+ horse", func() -> void: group.give_horses(units, k, 1), spare_horses > 0))
		grid.add_child(hb)

	_body.add_child(_label("Inventory", TEXT, 17))
	var spare: Dictionary = eq["spare"]
	if spare.is_empty():
		_body.add_child(_label("Nothing spare: everything is in use.", MUTED, 14))
	else:
		var ids := spare.keys()
		ids.sort_custom(func(a: String, b: String) -> bool: return units.item_kind(a) < units.item_kind(b) or (units.item_kind(a) == units.item_kind(b) and units.item_power(a) > units.item_power(b)))
		var lines := PackedStringArray()
		for id in ids:
			lines.append("%d %s" % [spare[id], units.item_name(id)])
		var il := _label(", ".join(lines), MUTED, 14)
		il.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_body.add_child(il)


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

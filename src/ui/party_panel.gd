class_name PartyPanel
extends PanelContainer
## A group's roll: its heroes, then each kind of soldier with how many, what they carry,
## their strength, wage and progress towards the next level.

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
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 18)
	_body.add_child(grid)
	for t in ["", "Soldier", "Strength", "Wage", "To next level", "Gear", "Worth"]:
		grid.add_child(_label(t, MUTED, 13))
	var keys := group.troops.keys()
	keys.sort_custom(func(a: String, b: String) -> bool:
		var ua := units.unit(a)
		var ub := units.unit(b)
		return ua["level"] > ub["level"] or (ua["level"] == ub["level"] and int(group.troops[a]) > int(group.troops[b])))
	for k in keys:
		var n := int(group.troops[k])
		var u := units.unit(k)
		grid.add_child(_label(str(n), TEXT, 14))
		grid.add_child(_label(units.name(k, n > 1), TEXT, 14))
		grid.add_child(_label("%.1f" % units.strength(k), TEXT, 14))
		grid.add_child(_label("%.1f" % units.wage(k), TEXT, 14))
		var step := units.xp_to_next(u["level"])
		var prog := "—" if step == INF else "%d%%" % roundi(100.0 * float(group.troop_xp.get(k, 0.0)) / (step * n))
		grid.add_child(_label(prog, MUTED, 14))
		var gear := PackedStringArray()
		for it in units.gear(k):
			gear.append(units.item_name(it))
		var gl := _label(", ".join(gear), MUTED, 13)
		gl.custom_minimum_size.x = 300
		gl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		grid.add_child(gl)
		grid.add_child(_label("%d" % units.gear_value(k), MUTED, 14))


func _label(text: String, color: Color, size_px: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size_px)
	return l

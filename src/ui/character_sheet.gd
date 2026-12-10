class_name CharacterSheet
extends PanelContainer
## A hero's character sheet: name, level and experience, attributes, skills and weapon
## proficiencies, with + buttons to spend unspent points. Rebuilt whenever something changes.

signal changed

const PANEL := Color(0.16, 0.14, 0.12, 0.97)
const TEXT := Color("efe3c8")
const MUTED := Color("a99a80")
const GOOD := Color("e0b850")
const GROUP_COLOURS := {"strength": Color("c97a5a"), "agility": Color("8fb36b"), "intelligence": Color("6f9fc9"), "charisma": Color("c99bd0")}

var hero: Hero
var editable := true
var group: Group # the hero's band, for wearing clothes
var sim: WorldSim # for culture names and who the characters in relations are
var _body: VBoxContainer


func _init() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(14)
	add_theme_stylebox_override("panel", sb)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(900, 560)
	add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 6)
	scroll.add_child(_body)


func show_hero(h: Hero, can_edit := true, g: Group = null, p_sim: WorldSim = null) -> void:
	hero = h
	editable = can_edit
	group = g
	sim = p_sim
	refresh()


func refresh() -> void:
	for c in _body.get_children():
		c.queue_free()
	if hero == null:
		return
	var r := CharacterRules.get_shared()

	var head := HBoxContainer.new()
	if editable:
		var name_edit := LineEdit.new()
		name_edit.text = hero.name
		name_edit.custom_minimum_size.x = 260
		name_edit.add_theme_font_size_override("font_size", 20)
		name_edit.text_submitted.connect(func(t: String) -> void:
			hero.name = t.strip_edges() if t.strip_edges() != "" else hero.name
			changed.emit())
		name_edit.focus_exited.connect(func() -> void:
			if name_edit.text.strip_edges() != "":
				hero.name = name_edit.text.strip_edges()
				changed.emit())
		head.add_child(name_edit)
	else:
		head.add_child(_label(hero.name, TEXT, 22))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var close := Button.new()
	close.text = "Close (C)"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func() -> void: visible = false)
	head.add_child(close)
	_body.add_child(head)

	var next := r.xp_for_level(hero.level + 1)
	_body.add_child(_label("Level %d   ·   experience %d / %d   ·   hit points %d / %d   ·   renown %d   ·   can lead %d men" % [
		hero.level, hero.xp, next, hero.hp, hero.max_hp(), hero.renown, hero.party_limit()], MUTED, 14))
	if hero.attribute_points + hero.skill_points + hero.proficiency_points > 0:
		_body.add_child(_label("To spend: %d attribute, %d skill, %d proficiency points" % [
			hero.attribute_points, hero.skill_points, hero.proficiency_points], GOOD, 15))

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 26)
	_body.add_child(cols)

	# left: attributes and proficiencies
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 230
	cols.add_child(left)
	left.add_child(_label("Attributes", TEXT, 17))
	for a in r.attributes:
		left.add_child(_row(r.attribute_name(a), str(hero.attribute(a)), GROUP_COLOURS[a],
			hero.can_raise_attribute(a), func() -> void: hero.raise_attribute(a),
			r.data["attributes"][a]["about"]))
	left.add_child(_gap())
	left.add_child(_label("Weapons (cap %d)" % hero.proficiency_cap(), TEXT, 17))
	for p in r.proficiencies:
		left.add_child(_row(r.proficiency_name(p), str(hero.proficiency(p)), MUTED,
			hero.can_raise_proficiency(p), func() -> void: hero.raise_proficiency(p), ""))

	# right: skills grouped by attribute, in two columns
	var right: VBoxContainer
	for a in r.attributes:
		if a == r.attributes[0] or a == r.attributes[2]:
			right = VBoxContainer.new()
			right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			right.custom_minimum_size.x = 270
			cols.add_child(right)
			right.add_child(_label("Skills" if a == r.attributes[0] else " ", TEXT, 17))
		for s in r.skills:
			if r.skill_attribute(s) != a:
				continue
			var scope := r.skill_scope(s)
			var tag := "" if scope == "personal" else ("  (party)" if scope == "party" else "  (leader)")
			var about: String = "%s\nNeeds %s: at most %d now." % [r.data["skills"][s]["about"], r.attribute_name(a), hero.skill_cap(s)]
			right.add_child(_row(r.skill_name(s) + tag, "%d / %d" % [hero.skill(s), hero.skill_cap(s)],
				GROUP_COLOURS[a], hero.can_raise_skill(s), func() -> void: hero.raise_skill(s), about))

	if sim != null:
		_reputation()


## Clothes, prestige and trustworthiness with each people, relations with characters.
func _reputation() -> void:
	_body.add_child(_gap())
	_body.add_child(_label("Reputation", TEXT, 17))
	_body.add_child(_label("Traits: %s  ·  beauty %+d, fertility ×%.1f, health ×%.1f" % [Traits.describe(hero),
		Traits.beauty(hero), Traits.fertility(hero), Traits.health(hero)], TEXT, 14))
	_body.add_child(_label("%s · gender opinion: %s · religion: %s" % ["Woman" if hero.female else "Man",
		Gender.law_name(hero.gender_opinion), hero.religion if hero.religion != "" else "to be decided"], TEXT, 14))
	var worn: String = hero.equipment.get("clothes", "")
	var line := HBoxContainer.new()
	line.add_child(_label("Wearing: %s" % (sim.units.item_name(worn) if worn != "" else "nothing much"), TEXT, 14))
	if editable and group != null:
		for id in group.items:
			if UnitDB.is_clothes(id):
				var b := Button.new()
				b.text = "Wear %s" % sim.units.item_name(id)
				b.focus_mode = Control.FOCUS_NONE
				b.add_theme_font_size_override("font_size", 13)
				b.pressed.connect(func() -> void:
					Reputation.wear(hero, group, id)
					changed.emit()
					refresh())
				line.add_child(b)
	_body.add_child(line)
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 22)
	for t in ["People", "Prestige", "name", "clothes", "gender", "Trustworthiness"]:
		grid.add_child(_label(t, MUTED, 13))
	for c in sim.units.cultures():
		var p := Reputation.prestige(hero, c)
		grid.add_child(_label(sim.units.rules["cultures"][c].get("adjective", c), TEXT, 14))
		grid.add_child(_label("%d" % p["total"], GOOD, 14))
		for part in ["name", "clothes", "gender"]:
			grid.add_child(_label("%d" % p[part], MUTED, 14))
		grid.add_child(_label("%d" % Reputation.trustworthiness(hero, c), TEXT, 14))
	_body.add_child(grid)
	_body.add_child(_label("Relations", TEXT, 15))
	if hero.relations.is_empty():
		_body.add_child(_label("No one has an opinion of you yet.", MUTED, 14))
	for id in hero.relations:
		var other := sim.character(int(id))
		_body.add_child(_label("%s: %d" % [other.name if other != null else "someone (#%d)" % int(id), int(hero.relations[id])], TEXT, 14))


func _row(label: String, value: String, colour: Color, can_raise: bool, raise: Callable, tip: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 26
	row.tooltip_text = tip
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	var dot := ColorRect.new()
	dot.color = colour
	dot.custom_minimum_size = Vector2(6, 16)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(dot)
	var l := _label(label, TEXT, 14)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.tooltip_text = tip
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(l)
	var v := _label(value, TEXT, 14)
	v.custom_minimum_size.x = 52
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	if editable:
		var b := Button.new()
		b.text = "+"
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(26, 24)
		b.add_theme_font_size_override("font_size", 13)
		b.disabled = not can_raise
		b.pressed.connect(func() -> void:
			raise.call()
			changed.emit()
			refresh())
		row.add_child(b)
	return row


func _gap() -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = 8
	return c


func _label(text: String, color: Color, size_px: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size_px)
	return l

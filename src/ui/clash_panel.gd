class_name ClashPanel
extends PanelBase
## Before each clash of a real-time battle (RTBattle): the player picks the men he fields, up
## to his share of the field; between clashes he fights another or withdraws.

signal fight(picks: Dictionary)
signal withdraw

var battle: RTBattle
var _spins := {} # unit key -> SpinBox
var _total: Label


func panel_size() -> Vector2:
	return Vector2(640, 520)


## Pick the men for the next clash (after the last one's outcome, if any).
func ask(b: RTBattle) -> void:
	battle = b
	clear()
	_spins.clear()
	var head := HBoxContainer.new()
	head.add_child(label("Battle with %s" % b.foe.name, TEXT, 21))
	_body.add_child(head)
	if b.clashes > 0:
		_body.add_child(label(b.log[-1], GOOD if b.sim.report["winner"] == 0 else BAD, 15))
		_body.add_child(label("Your men: %.0f spirits, %d fit. Theirs: %.0f spirits, %d fit." % [b.me.morale, b.me.fit_count(), b.foe.morale, b.foe.fit_count()], TEXT, 14))
	# the field: where it is fought, what it looks like
	var g := b.field()
	var where := ("hilly " if g.rough else "") + g.kind + (" by a river" if g.river > 0 else "")
	_body.add_child(label("The field: %s, 3 by 2 km." % where, TEXT, 14))
	var pic := TextureRect.new()
	pic.texture = g.preview(300)
	pic.custom_minimum_size = Vector2(300, 200)
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	_body.add_child(pic)
	var caps := b.caps()
	_body.add_child(label("You may field %d men; they will field %d." % [caps[0], caps[1]], TEXT, 15))
	var auto := RTSim.pick_auto(b.me, int(caps[0]))
	var keys: Array = []
	for k in b.me.troops:
		if b.me.fit(k) > 0:
			keys.append(k)
	keys.sort_custom(func(x: String, y: String) -> bool: return b.me.fit(x) > b.me.fit(y))
	for k in keys:
		var row := HBoxContainer.new()
		var name := label("%s (%d fit)" % [b.units.name(k, true), b.me.fit(k)], TEXT, 14)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name)
		var sp := SpinBox.new()
		sp.min_value = 0
		sp.max_value = b.me.fit(k)
		sp.value = int(auto.get(k, 0))
		sp.value_changed.connect(func(_v: float) -> void: _count())
		row.add_child(sp)
		_spins[k] = sp
		_body.add_child(row)
	_total = label("", TEXT, 15)
	_body.add_child(_total)
	var h := HBoxContainer.new()
	h.add_child(button("By share", func() -> void:
		for k in _spins:
			_spins[k].value = int(auto.get(k, 0))))
	h.add_child(button("None", func() -> void:
		for k in _spins:
			_spins[k].value = 0))
	h.add_child(button("Fight" if b.clashes == 0 else "Fight another clash", func() -> void:
		var picks := {}
		for k in _spins:
			if int(_spins[k].value) > 0:
				picks[k] = int(_spins[k].value)
		if picks.is_empty():
			return
		visible = false
		fight.emit(picks)))
	if b.clashes > 0:
		h.add_child(button("Withdraw", func() -> void:
			visible = false
			withdraw.emit()))
	_body.add_child(h)
	_count()
	visible = true


func _count() -> void:
	var n := 0
	for k in _spins:
		n += int(_spins[k].value)
	var cap: int = battle.caps()[0]
	_total.text = "%d of %d picked%s" % [n, cap, " — the first %d go" % cap if n > cap else ""]
	_total.add_theme_color_override("font_color", BAD if n > cap else TEXT)

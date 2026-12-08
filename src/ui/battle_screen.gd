class_name BattleScreen
extends PanelBase
## The player's battle (TacticalBattle): both sides' men and morale, the running account,
## and either the event on hand with its choices or the orders for the next round. At the
## end, the outcome and the spoils.

signal finished(report: Dictionary)

var battle: TacticalBattle
var _done_sent := false


func panel_size() -> Vector2:
	return Vector2(1000, 640)


func open(b: TacticalBattle) -> void:
	battle = b
	_done_sent = false
	refresh()
	visible = true


func refresh() -> void:
	clear()
	var b := battle
	var head := HBoxContainer.new()
	head.add_child(label("Battle against %s" % b.foe.name, TEXT, 21))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	head.add_child(label("%s   ·   round %d" % [b.terrain.get("name", ""), b.round], MUTED, 14))
	_body.add_child(head)

	var sides := HBoxContainer.new()
	sides.add_theme_constant_override("separation", 30)
	sides.add_child(_side("You", b.me, b.start_men[0], b.morale[0]))
	sides.add_child(_side(b.foe.name, b.foe, b.start_men[1], b.morale[1]))
	_body.add_child(sides)

	var text := RichTextLabel.new()
	text.bbcode_enabled = false
	text.custom_minimum_size = Vector2(960, 230)
	text.scroll_following = true
	text.add_theme_color_override("default_color", TEXT)
	text.add_theme_font_size_override("normal_font_size", 14)
	text.text = "\n".join(b.log)
	_body.add_child(text)

	match b.state:
		"event":
			_body.add_child(label(b.event["title"], GOOD, 19))
			var t := label(b.event["text"], TEXT, 15)
			t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			t.custom_minimum_size.x = 940
			_body.add_child(t)
			var list := VBoxContainer.new()
			var choices := b.choices()
			for i in choices.size():
				var c: Dictionary = choices[i]
				var txt: String = c["choice"]["text"]
				if c["hint"] != "":
					txt += "   (%s)" % c["hint"]
				var btn := button(txt, func() -> void:
					b.choose(i)
					refresh(), c["ok"])
				btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
				list.add_child(btn)
			_body.add_child(list)
		"orders":
			_body.add_child(label("Your orders", GOOD, 19))
			var flow := HFlowContainer.new()
			flow.add_theme_constant_override("h_separation", 8)
			for o in b.orders():
				var btn := button(o["order"]["name"], func() -> void:
					b.give_order(o["id"])
					refresh(), o["ok"])
				btn.tooltip_text = o["order"]["about"] + ("\n" + o["hint"] if o["hint"] != "" else "")
				flow.add_child(btn)
			_body.add_child(flow)
		"done":
			var rep: Dictionary = b.report
			var outcome := "Neither side gives way."
			if rep["winner"] == 0:
				outcome = "Victory."
			elif rep["winner"] == 1:
				outcome = "Defeat."
			elif rep.get("retreat", false):
				outcome = "You withdraw."
			_body.add_child(label("%s  You lost %d men, they lost %d." % [outcome, rep["lost"][0], rep["lost"][1]], GOOD, 18))
			var row := HBoxContainer.new()
			row.add_child(button("Continue", func() -> void:
				visible = false
				if not _done_sent:
					_done_sent = true
					finished.emit(rep)))
			_body.add_child(row)


func _side(title_text: String, g: Group, start: int, morale: float) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 460
	v.add_child(label(title_text, TEXT, 17))
	v.add_child(label("%d of %d men standing" % [g.troop_count(), start], MUTED, 14))
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 1.4
	bar.value = clampf(morale, 0.0, 1.4)
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(420, 14)
	var fill := StyleBoxFlat.new()
	fill.bg_color = GOOD if morale > 0.6 else BAD
	bar.add_theme_stylebox_override("fill", fill)
	v.add_child(label("Morale", MUTED, 12))
	v.add_child(bar)
	return v

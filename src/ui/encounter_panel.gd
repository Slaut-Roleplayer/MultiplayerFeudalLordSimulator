class_name EncounterPanel
extends PanelContainer
## Meeting another group on the map: who they are, and what to do (fight, or leave). After a
## fight, the battle report.

signal attack(other: Group)
signal leave
signal spoils(other: Group, loot: Dictionary)

const PANEL := Color(0.16, 0.14, 0.12, 0.97)
const TEXT := Color("efe3c8")
const MUTED := Color("a99a80")

var _text: RichTextLabel
var _buttons: HBoxContainer


func _init() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(16)
	add_theme_stylebox_override("panel", sb)
	custom_minimum_size = Vector2(560, 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	add_child(box)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.custom_minimum_size = Vector2(530, 0)
	_text.add_theme_color_override("default_color", TEXT)
	_text.add_theme_font_size_override("normal_font_size", 15)
	_text.add_theme_font_size_override("bold_font_size", 20)
	box.add_child(_text)
	_buttons = HBoxContainer.new()
	_buttons.add_theme_constant_override("separation", 10)
	box.add_child(_buttons)


func meet(me: Group, other: Group, units: UnitDB) -> void:
	_text.text = "[b]%s[/b]\n%d men: %s\nTheir strength %d, yours %d." % [other.name, other.fit_count(),
		other.describe_troops(units), other.strength(units), me.strength(units)]
	_set_buttons([["Attack", func() -> void: attack.emit(other)], ["Leave", func() -> void: leave.emit()]])
	visible = true


## A lord's army comes for the player (to break his siege): fight, or give way.
func relief(me: Group, other: Group, units: UnitDB, why: String, give_way: Callable) -> void:
	_text.text = "[b]%s[/b] comes %s.\n%d men: %s\nTheir strength %d, yours %d." % [other.name, why, other.fit_count(),
		other.describe_troops(units), other.strength(units), me.strength(units)]
	_set_buttons([["Fight", func() -> void: attack.emit(other)], ["Give way", give_way]])
	visible = true


func report(rep: Dictionary, me: Group, other: Group) -> void:
	var lines := PackedStringArray(["[b]Battle[/b]"])
	var shown: Array = rep["log"]
	for l in shown.slice(maxi(0, shown.size() - 6)):
		lines.append(l)
	var outcome := "Neither side gives way."
	if rep["winner"] == 0:
		outcome = "You win."
	elif rep["winner"] == 1:
		outcome = "You are beaten."
	elif rep.get("retreat", false):
		outcome = "You withdraw."
	lines.append("")
	var hurt: Array = rep.get("wounded", [0, 0])
	lines.append("[b]%s[/b] You lost %d men (%d of them wounded), they lost %d (%d wounded)." % [outcome, rep["lost"][0], hurt[0], rep["lost"][1], hurt[1]])
	if other in rep.get("destroyed", []):
		lines.append("%s is no more." % other.name)
	elif other.troop_count() > 0:
		lines.append("[color=#a99a80]%s has %d men left.[/color]" % [other.name, other.troop_count()])
	_text.text = "\n".join(lines)
	if rep["winner"] == 0 and rep.has("loot"):
		_set_buttons([["Take the spoils", func() -> void: spoils.emit(other, rep["loot"])], ["Close", func() -> void: leave.emit()]])
	else:
		_set_buttons([["Close", func() -> void: leave.emit()]])
	visible = true


func _set_buttons(list: Array) -> void:
	for c in _buttons.get_children():
		c.queue_free()
	for entry in list:
		var b := Button.new()
		b.text = entry[0]
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(entry[1])
		_buttons.add_child(b)

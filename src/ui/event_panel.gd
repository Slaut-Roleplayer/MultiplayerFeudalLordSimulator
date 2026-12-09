class_name EventPanel
extends PanelBase
## An event on the journey (CampaignEvents): its text and choices; then what came of the
## choice (the roll, the outcome, what changed), and on to the next event or a fight.

signal fight(spec: Dictionary)

var events: CampaignEvents
var event := {}


func panel_size() -> Vector2:
	return Vector2(760, 420)


func open(e: Dictionary, ev: CampaignEvents) -> void:
	events = ev
	event = e
	clear()
	_body.add_child(label(e["title"], GOOD, 21))
	var t := label(e["text"], TEXT, 15)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.custom_minimum_size.x = 720
	_body.add_child(t)
	_body.add_child(Control.new())
	for c in ev.choices(e):
		var txt: String = c["choice"]["text"]
		if c["hint"] != "":
			txt += "   (%s)" % c["hint"]
		var i: int = c["index"]
		var b := button(txt, func() -> void: _choose(i), c["ok"])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_body.add_child(b)
	visible = true


func _choose(i: int) -> void:
	var res := events.choose(event, i)
	clear()
	_body.add_child(label(event["title"], GOOD, 21))
	var r: Dictionary = res["roll"]
	if not r.is_empty():
		_body.add_child(label("%s roll: %d + %d = %d against %d — %s" % [r["skill"], r["die"], r["mod"], r["total"], r["dc"],
			"success" if r["ok"] else "failure"], GOOD if r["ok"] else BAD, 15))
	if res["text"] != "":
		var t := label(res["text"], TEXT, 15)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		t.custom_minimum_size.x = 720
		_body.add_child(t)
	if res["summary"] != "":
		_body.add_child(label(res["summary"], MUTED, 14))
	changed.emit()
	var next: Dictionary = res["next"]
	var f: Dictionary = res["fight"]
	_body.add_child(button("Continue", func() -> void:
		if not f.is_empty():
			visible = false
			fight.emit(f)
		elif not next.is_empty():
			open(next, events)
		else:
			visible = false
			closed.emit()))

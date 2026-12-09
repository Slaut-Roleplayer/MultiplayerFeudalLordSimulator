class_name TavernPanel
extends PanelBase
## The tavern (or mead hall, tea house...) of a settlement: the quests on offer there, and
## the player's own quests. Opened with no settlement, it is just the quest log.

var board: QuestBoard
var settlement_id := -1


func panel_size() -> Vector2:
	return Vector2(860, 520)


func open(p_board: QuestBoard, p_settlement := -1) -> void:
	board = p_board
	settlement_id = p_settlement
	refresh()
	visible = true


func refresh() -> void:
	clear()
	var ctx := board.ctx
	if settlement_id >= 0:
		var m := ctx.sim.market_of(settlement_id)
		var place := QuestLib.tavern_name(m.culture)
		title("The %s of %s" % [place, m.settlement["name"]])
		var offers := board.offers_at(settlement_id)
		if offers.is_empty():
			_body.add_child(label("Nobody here has work for you today.", MUTED, 14))
		for q in offers:
			_body.add_child(label(q.title, GOOD, 16))
			var t := label(q.text, TEXT, 14)
			t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			t.custom_minimum_size.x = 800
			_body.add_child(t)
			var b := button("Accept", func() -> void:
				board.accept(q)
				changed.emit()
				refresh())
			b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			_body.add_child(b)
		_body.add_child(Control.new())
	else:
		title("Your quests")
	_body.add_child(label("Your quests", TEXT, 17))
	if board.active.is_empty():
		_body.add_child(label("None.", MUTED, 14))
	for q in board.active:
		var row := HBoxContainer.new()
		row.add_child(label(q.status(ctx), TEXT, 14))
		for act in q.actions(ctx):
			var go: Callable = act["do"]
			row.add_child(button(act["label"], func() -> void:
				go.call()
				board.tidy()
				changed.emit()
				refresh(), act["ok"]))
		row.add_child(button("Give up", func() -> void:
			board.abandon(q)
			changed.emit()
			refresh()))
		_body.add_child(row)

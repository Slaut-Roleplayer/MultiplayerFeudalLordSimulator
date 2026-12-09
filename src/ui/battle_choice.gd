class_name BattleChoice
extends PanelBase
## Before a fight: fight it yourself on the field (RTView), or command from the rear and let
## the round-by-round battle settle it (BattleScreen).

signal chosen(real_time: bool)


func panel_size() -> Vector2:
	return Vector2(560, 220)


func ask(me: Group, foe: Group) -> void:
	clear()
	title("Battle with %s" % foe.name)
	_body.add_child(label("%d men against your %d." % [foe.fit_count(), me.fit_count()], TEXT, 15))
	var h := HBoxContainer.new()
	h.add_child(button("Fight it yourself", func() -> void:
		visible = false
		chosen.emit(true)))
	h.add_child(button("Command from the rear", func() -> void:
		visible = false
		chosen.emit(false)))
	_body.add_child(h)
	visible = true

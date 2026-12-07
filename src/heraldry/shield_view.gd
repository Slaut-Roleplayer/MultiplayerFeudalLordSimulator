@tool
class_name ShieldView
extends Control
## Draws a CoatOfArms, scaled to fit this control and centred in it.

@export var arms: CoatOfArms:
	set(value):
		arms = value
		queue_redraw()

@export var shading := true:
	set(value):
		shading = value
		queue_redraw()


func _draw() -> void:
	if arms == null:
		return
	# Leave room for the outer outline, which is centred on the shield's edge.
	var k := minf((size.x - 4.0) / (Heraldry.W + 3.0), (size.y - 4.0) / (Heraldry.H + 3.0))
	if k <= 0.0:
		return
	var offset := (size - Vector2(Heraldry.W, Heraldry.H) * k) * 0.5
	draw_set_transform(offset, 0.0, Vector2(k, k))
	Heraldry.paint_arms(self, arms, k, shading)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

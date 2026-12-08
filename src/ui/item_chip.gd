class_name ItemChip
extends HBoxContainer
## An item shown as its icon and a count, the full name on hover. Optional button next to it.

const TEXT := Color("efe3c8")


static func make(units: UnitDB, id: String, n: int, button_text := "", action := Callable()) -> ItemChip:
	var c := ItemChip.new()
	c.add_theme_constant_override("separation", 3)
	c.tooltip_text = units.item_name(id)
	c.mouse_filter = Control.MOUSE_FILTER_PASS
	var tex := units.icon(id)
	if tex != null:
		var r := TextureRect.new()
		r.texture = tex
		r.custom_minimum_size = Vector2(34, 34)
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		r.tooltip_text = c.tooltip_text
		c.add_child(r)
	var l := Label.new()
	l.text = "%d" % n if tex != null else "%d %s" % [n, units.item_name(id)]
	l.add_theme_color_override("font_color", TEXT)
	l.add_theme_font_size_override("font_size", 13)
	l.tooltip_text = c.tooltip_text
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	c.add_child(l)
	if button_text != "":
		var b := Button.new()
		b.text = button_text
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 12)
		b.pressed.connect(action)
		c.add_child(b)
	return c

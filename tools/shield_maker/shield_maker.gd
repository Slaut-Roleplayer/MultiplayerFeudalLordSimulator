extends Control
## Shield maker: build coats of arms by hand, or roll them the way AI lords will get theirs.
##
## Command-line options (after "--"), mainly for automated checks:
##   --seed=N            start from this seed
##   --code=CODE         start from these arms
##   --export            save a PNG of the arms on start
##   --screenshot=PATH   save a screenshot of the window, then quit

const BG := Color("1b1815")
const PANEL := Color("29241f")
const TEXT := Color("efe3c8")
const MUTED := Color("a99a80")
const WARN := Color("f0a04b")
const GRASS := Color("6e7b45")
const PARCHMENT := Color("d8c59c")
const GALLERY_COUNT := 20

var arms := CoatOfArms.new()
var big: ShieldView
var tokens: Array[ShieldView] = []
var blazon_label: Label
var warn_label: Label
var code_edit: LineEdit
var status_label: Label
var seed_box: SpinBox
var gallery: GridContainer
var count_picker: OptionButton
var pickers := {} # field -> [OptionButton, ids]
var swatches := {} # field -> [row Control, buttons]
var _syncing := false


func _ready() -> void:
	_build_ui()
	var args := _user_args()
	seed_box.set_value_no_signal(float(args.get("seed", "1")))
	_roll_from_seed()
	if args.has("code"):
		var a := CoatOfArms.from_code(args["code"])
		if a != null:
			arms = a
			_refresh()
	if args.has("export"):
		await _export_png()
	if args.has("screenshot"):
		await _screenshot(args["screenshot"])


# --- Actions -----------------------------------------------------------------

func _roll_from_seed() -> void:
	var s := int(seed_box.value)
	var rng := RandomNumberGenerator.new()
	rng.seed = s
	arms = CoatOfArms.random(rng)
	_refresh()
	_fill_gallery(s)


func _on_seed_changed(_value: float) -> void:
	_roll_from_seed()


func _on_roll_pressed() -> void:
	seed_box.value = randi_range(1, 999999) # emits value_changed -> new arms


func _on_cadet_pressed() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	arms = arms.differenced(rng)
	_refresh()
	status_label.text = "Cadet branch: one small change from the parent arms."


func _on_pick(index: int, field: String, ids: Array) -> void:
	if _syncing:
		return
	arms.set(field, ids[index])
	_refresh()


func _on_count(index: int) -> void:
	if _syncing:
		return
	arms.count = index + 1
	_refresh()


func _on_swatch(field: String, tincture: String) -> void:
	arms.set(field, tincture)
	_refresh()


func _apply_code(_text := "") -> void:
	var a := CoatOfArms.from_code(code_edit.text)
	if a == null:
		status_label.text = "That code doesn't parse. Format: division.t1.t2.ordinary.tincture.charge.count.tincture"
		return
	arms = a
	_refresh()
	status_label.text = "Arms loaded from code."


func _copy_code() -> void:
	DisplayServer.clipboard_set(arms.to_code())
	status_label.text = "Code copied."


func _on_gallery_input(event: InputEvent, a: CoatOfArms) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		arms = a.duplicate_arms()
		_refresh()


func _export_png() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(500, 600)
	vp.transparent_bg = true
	vp.msaa_2d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var view := ShieldView.new()
	view.size = Vector2(vp.size)
	view.arms = arms
	vp.add_child(view)
	add_child(vp)
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("user://shields")
	var path := "user://shields/%s.png" % arms.to_code()
	var err := img.save_png(path)
	vp.queue_free()
	if err == OK:
		status_label.text = "Saved " + ProjectSettings.globalize_path(path)
	else:
		status_label.text = "Could not save the PNG (error %d)." % err


func _open_export_folder() -> void:
	DirAccess.make_dir_recursive_absolute("user://shields")
	OS.shell_open(ProjectSettings.globalize_path("user://shields"))


func _screenshot(path: String) -> void:
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	get_tree().quit()


# --- Sync UI with the arms -----------------------------------------------------

func _refresh() -> void:
	_syncing = true
	for field in pickers:
		var ob: OptionButton = pickers[field][0]
		var ids: Array = pickers[field][1]
		ob.select(maxi(0, ids.find(arms.get(field))))
	count_picker.select(clampi(arms.count, 1, 3) - 1)
	for field in swatches:
		var current: String = arms.get(field)
		var buttons: Array = swatches[field][1]
		for i in buttons.size():
			_style_swatch(buttons[i], Heraldry.TINCTURES[i], Heraldry.TINCTURES[i] == current)
	_syncing = false

	# Grey out what doesn't apply to these arms.
	_set_active(swatches["t2"][0], arms.division != "plain")
	_set_active(swatches["t_ord"][0], arms.ordinary != "none")
	_set_active(swatches["t_charge"][0], arms.charge != "none")
	count_picker.disabled = arms.charge == "none"

	big.arms = arms
	for t in tokens:
		t.arms = arms
	blazon_label.text = arms.blazon()
	var w := arms.tincture_warnings()
	warn_label.text = "\n".join(w)
	warn_label.visible = not w.is_empty()
	code_edit.text = arms.to_code()


func _set_active(row: Control, on: bool) -> void:
	row.modulate.a = 1.0 if on else 0.35


func _fill_gallery(s: int) -> void:
	for child in gallery.get_children():
		gallery.remove_child(child)
		child.queue_free()
	for i in GALLERY_COUNT:
		var rng := RandomNumberGenerator.new()
		rng.seed = s * 7919 + i + 1
		var a := CoatOfArms.random(rng)
		var v := ShieldView.new()
		v.arms = a
		v.custom_minimum_size = Vector2(58, 70)
		v.tooltip_text = a.blazon()
		v.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		v.gui_input.connect(_on_gallery_input.bind(a))
		gallery.add_child(v)


# --- Building the UI ---------------------------------------------------------

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	margin.add_child(row)
	row.add_child(_build_editor())
	row.add_child(_build_preview())
	row.add_child(_build_generator())


func _build_editor() -> Control:
	var panel := _panel(330)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	scroll.add_child(box)

	_heading(box, "Field")
	box.add_child(_picker("division", Heraldry.DIVISIONS, func(id): return Heraldry.DIVISION_WORDS[id]))
	box.add_child(_swatch_row("t1", "Main tincture"))
	box.add_child(_swatch_row("t2", "Second tincture"))

	_heading(box, "Ordinary")
	box.add_child(_picker("ordinary", Heraldry.ORDINARIES, func(id): return _cap(Heraldry.ORDINARY_WORDS[id])))
	box.add_child(_swatch_row("t_ord", "Tincture"))

	_heading(box, "Charge")
	var charge_ids := ["none"]
	charge_ids.append_array(ChargeLibrary.ids())
	box.add_child(_picker("charge", charge_ids, func(id): return "None" if id == "none" else _cap(ChargeLibrary.display_name(id))))
	count_picker = OptionButton.new()
	for n in ["One", "Two", "Three"]:
		count_picker.add_item(n)
	count_picker.item_selected.connect(_on_count)
	box.add_child(count_picker)
	box.add_child(_swatch_row("t_charge", "Tincture"))

	_heading(box, "Code")
	code_edit = LineEdit.new()
	code_edit.placeholder_text = "per_pale.gu.or.none.ar.mullet.1.ar"
	code_edit.text_submitted.connect(_apply_code)
	box.add_child(code_edit)
	var code_row := HBoxContainer.new()
	code_row.add_child(_button("Apply code", _apply_code))
	code_row.add_child(_button("Copy", _copy_code))
	box.add_child(code_row)

	_heading(box, "Export")
	var ex_row := HBoxContainer.new()
	ex_row.add_child(_button("Save PNG", _export_png))
	ex_row.add_child(_button("Open folder", _open_export_folder))
	box.add_child(ex_row)
	status_label = _label("", MUTED, 13)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(status_label)
	return panel


func _build_preview() -> Control:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)

	big = ShieldView.new()
	big.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	big.size_flags_vertical = Control.SIZE_EXPAND_FILL
	big.custom_minimum_size = Vector2(250, 300)
	v.add_child(big)

	blazon_label = _label("", TEXT, 22)
	blazon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	blazon_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(blazon_label)
	warn_label = _label("", WARN, 14)
	warn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	warn_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(warn_label)

	# The same arms at map-token sizes, on the two kinds of ground they'll sit on.
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation", 0)
	strip.add_child(_token_ground(GRASS, "Grassland"))
	strip.add_child(_token_ground(PARCHMENT, "Parchment map"))
	v.add_child(strip)
	return v


func _token_ground(color: Color, caption: String) -> Control:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	p.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 14)
	p.add_child(h)
	var dark := color.get_luminance() > 0.5
	h.add_child(_label(caption, Color("2a241c") if dark else Color("f3ead6"), 13))
	for s in [64.0, 40.0, 24.0]:
		var t := ShieldView.new()
		t.custom_minimum_size = Vector2(s, s * 1.2)
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(t)
		tokens.append(t)
	return p


func _build_generator() -> Control:
	var panel := _panel(296)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	_heading(box, "Generator")
	var info := _label("Every seed gives the same arms, so a lord's shield can be stored as one number.", MUTED, 13)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(info)
	var seed_row := HBoxContainer.new()
	seed_row.add_child(_label("Seed", TEXT, 15))
	seed_box = SpinBox.new()
	seed_box.min_value = 0
	seed_box.max_value = 999999
	seed_box.step = 1
	seed_box.rounded = true
	seed_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_box.value_changed.connect(_on_seed_changed)
	seed_row.add_child(seed_box)
	box.add_child(seed_row)
	var btns := HBoxContainer.new()
	btns.add_child(_button("Roll new", _on_roll_pressed))
	btns.add_child(_button("Cadet branch", _on_cadet_pressed))
	box.add_child(btns)

	_heading(box, "More from this seed")
	box.add_child(_label("Click one to edit it.", MUTED, 13))
	gallery = GridContainer.new()
	gallery.columns = 4
	gallery.add_theme_constant_override("h_separation", 10)
	gallery.add_theme_constant_override("v_separation", 10)
	box.add_child(gallery)
	return panel


# --- Small UI helpers ----------------------------------------------------------

func _picker(field: String, ids: Array, namer: Callable) -> OptionButton:
	var ob := OptionButton.new()
	for id in ids:
		ob.add_item(namer.call(id))
	ob.item_selected.connect(_on_pick.bind(field, ids))
	pickers[field] = [ob, ids]
	return ob


func _swatch_row(field: String, caption: String) -> Control:
	var v := VBoxContainer.new()
	v.add_child(_label(caption, MUTED, 13))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	v.add_child(h)
	var buttons := []
	for t in Heraldry.TINCTURES:
		var b := Button.new()
		b.custom_minimum_size = Vector2(34, 34)
		b.tooltip_text = t.capitalize()
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_on_swatch.bind(field, t))
		h.add_child(b)
		buttons.append(b)
	swatches[field] = [v, buttons]
	return v


func _style_swatch(b: Button, tincture: String, selected: bool) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Heraldry.paint(tincture)
	sb.set_corner_radius_all(5)
	sb.set_border_width_all(3 if selected else 1)
	sb.border_color = TEXT if selected else Color(0, 0, 0, 0.6)
	for state in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(state, sb)


func _panel(width: float) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size.x = width
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(14)
	p.add_theme_stylebox_override("panel", sb)
	return p


func _heading(box: Control, text: String) -> void:
	var l := _label(text, TEXT, 17)
	box.add_child(l)


func _label(text: String, color: Color, size_px: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size_px)
	return l


func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(action)
	return b


static func _cap(s: String) -> String:
	return s.substr(0, 1).to_upper() + s.substr(1)


static func _user_args() -> Dictionary:
	var out := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			out[kv[0]] = kv[1] if kv.size() > 1 else ""
	return out

class_name RTView
extends Control
## The real-time battle on screen (RTSim underneath), seen from above.
##
## You are the gold-ringed circle. Move with the keys in data/battle/controls.json (by their
## place on the keyboard: W A S D on QWERTY are Z Q S D on AZERTY), aim with the mouse, strike
## or shoot with the left button. Pick groups with 1-4 (0 or ` for all), then give orders:
## F1 move to the cursor, F2 follow me, F3 hold, F4 charge; F5-F9 line, loose, shield wall,
## square, wedge; F10 fire at will / hold fire, F11 skirmish. Space pauses, the mouse wheel
## zooms, Escape twice retreats.

signal finished(report: Dictionary)

const STEP := 1.0 / 30.0
const CONTROLS := "res://data/battle/controls.json"
const GROUP_NAMES := {"infantry": "Infantry", "cavalry": "Cavalry", "missile": "Archers", "missile_cavalry": "Horse archers"}

var sim: RTSim
var colours := [Color(0.25, 0.45, 0.75), Color(0.75, 0.25, 0.2)]
var keys := {}
var selected: Array = RTSim.GROUPS.duplicate()
var zoom := 1.0
var cam := Vector2.ZERO
var paused := false
var _acc := 0.0
var _fallen: Array[Dictionary] = [] # {pos, side}
var _escape_at := -100.0
var _over_at := -1.0
var _font: Font
var _vp: SubViewport # the field in 3D (FieldScene), seen from above by _eye
var _eye: Camera3D
var speed := 1.0 # time runs this many times faster (controls.json faster / slower)
var _free := false # the player dragged the view away: it stops following the hero
var _drag := false


func start(p_sim: RTSim, my_colour: Color, their_colour: Color) -> void:
	sim = p_sim
	colours = [my_colour, their_colour]
	keys = JSON.parse_string(FileAccess.get_file_as_string(CONTROLS))
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	_font = ThemeDB.fallback_font
	cam = sim._home(0, "infantry")
	zoom = 6.0
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	_vp.add_child(FieldScene.build(sim.ground))
	_eye = Camera3D.new()
	_eye.projection = Camera3D.PROJECTION_ORTHOGONAL
	_eye.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_eye.far = 3000.0
	_vp.add_child(_eye)
	_eye.current = true
	grab_focus()


func _key(name: String) -> Key:
	return OS.find_keycode_from_string(name)


func _process(delta: float) -> void:
	if sim == null:
		return
	if sim.state == "done":
		if _over_at < 0.0:
			_over_at = Time.get_ticks_msec() / 1000.0
		queue_redraw()
		return
	if not paused:
		_read_hero()
		_acc += minf(delta, 0.1) * speed
		while _acc >= STEP:
			_acc -= STEP
			var before := _living()
			sim.step(STEP)
			_note_fallen(before)
	if not _free:
		var me := sim.hero
		var follow := me.pos if me != null and me.active() else sim._centre(0, "infantry", cam)
		cam = cam.lerp(follow, minf(1.0, delta * 4.0))
	queue_redraw()


func _read_hero() -> void:
	var v := Vector2.ZERO
	if Input.is_physical_key_pressed(_key(keys["up"])):
		v.y -= 1
	if Input.is_physical_key_pressed(_key(keys["down"])):
		v.y += 1
	if Input.is_physical_key_pressed(_key(keys["left"])):
		v.x -= 1
	if Input.is_physical_key_pressed(_key(keys["right"])):
		v.x += 1
	sim.hero_move = v
	sim.hero_aim = to_world(get_local_mouse_position())
	sim.hero_attack = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)


func _living() -> Dictionary:
	var d := {}
	for m in sim.soldiers:
		if m.alive:
			d[m] = true
	return d


func _note_fallen(before: Dictionary) -> void:
	for m in before:
		if not m.alive:
			_fallen.append({"pos": m.pos, "side": m.side})


func _label(name: String) -> String:
	return OS.get_keycode_string(DisplayServer.keyboard_get_label_from_physical(_key(name)))


func to_world(p: Vector2) -> Vector2:
	return (p - size * 0.5) / zoom + cam


func to_screen(p: Vector2) -> Vector2:
	return (p - cam) * zoom + size * 0.5


# --- orders ------------------------------------------------------------------------

func _gui_input(e: InputEvent) -> void:
	if sim == null:
		return
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_RIGHT:
		_drag = e.pressed
		accept_event()
		return
	if e is InputEventMouseMotion and _drag:
		cam -= e.relative / zoom
		cam = cam.clamp(Vector2.ZERO, sim.field)
		_free = true
		accept_event()
		return
	if e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = minf(30.0, zoom * 1.15)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = maxf(minf(size.x / sim.field.x, size.y / sim.field.y) * 0.9, zoom / 1.15)
		elif sim.state == "done" and Time.get_ticks_msec() / 1000.0 - _over_at > 0.5:
			finished.emit(sim.report)
		accept_event()
	elif e is InputEventKey and e.pressed and not e.echo:
		_key_order(e)
		accept_event()


func _key_order(e: InputEventKey) -> void:
	var k := e.physical_keycode
	if sim.state == "done":
		finished.emit(sim.report)
		return
	for name in keys["groups"]:
		if k == _key(name):
			var g: String = keys["groups"][name]
			selected = RTSim.GROUPS.duplicate() if g == "all" else [g]
			return
	for name in keys["orders"]:
		if k == _key(name):
			sim.order(0, selected, keys["orders"][name], to_world(get_local_mouse_position()))
			return
	for name in keys["formations"]:
		if k == _key(name):
			sim.formation(0, selected, keys["formations"][name])
			return
	for name in keys["fire"]:
		if k == _key(name):
			if keys["fire"][name] == "fire_toggle":
				sim.toggle_fire(0, selected)
			else:
				sim.toggle_skirmish(0, selected)
			return
	if k == _key(keys["pause"]):
		paused = not paused
	elif k == _key(keys["faster"]):
		speed = minf(8.0, speed * 2.0)
	elif k == _key(keys["slower"]):
		speed = maxf(1.0, speed / 2.0)
	elif k == _key(keys["centre"]):
		_free = false
	elif k == _key(keys["retreat"]):
		var now := Time.get_ticks_msec() / 1000.0
		if now - _escape_at < 2.0:
			sim.retreat()
		_escape_at = now


# --- drawing -----------------------------------------------------------------------

func _draw() -> void:
	if sim == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.08, 0.08, 0.07))
	# the field, rendered from above to match the view
	_vp.size = Vector2i(maxi(1, int(size.x)), maxi(1, int(size.y)))
	_eye.size = size.y / zoom # an orthographic camera's size is the height it sees, in metres
	_eye.position = Vector3(cam.x, 1500.0, cam.y)
	draw_texture(_vp.get_texture(), Vector2.ZERO)
	var rad := maxf(float(sim.r["radius"]) * zoom, 2.5) # men stay visible when zoomed out
	for f in _fallen:
		var p := to_screen(f["pos"])
		draw_line(p + Vector2(-rad, -rad) * 0.5, p + Vector2(rad, rad) * 0.5, Color(0.2, 0.12, 0.1, 0.6), 1.0)
		draw_line(p + Vector2(-rad, rad) * 0.5, p + Vector2(rad, -rad) * 0.5, Color(0.2, 0.12, 0.1, 0.6), 1.0)
	for m in sim.soldiers:
		if m.gone:
			continue
		_draw_man(m, rad)
	for a in sim.arrows:
		var p := to_screen(a["pos"])
		var v: Vector2 = a["vel"]
		draw_line(p, p - v.normalized() * maxf(0.8 * zoom, 3.0), Color(0.15, 0.1, 0.05), 1.0)
	_draw_hud()
	_draw_minimap()


func _draw_man(m: RTSoldier, rad: float) -> void:
	var p := to_screen(m.pos)
	var col: Color = colours[m.side]
	if m.fleeing:
		col = col.lerp(Color(0.6, 0.6, 0.6), 0.5)
	var r := rad * (1.35 if m.mounted else 1.0) * (1.25 if m == sim.hero else 1.0)
	if m.side == 0 and m.group in selected and m != sim.hero:
		draw_arc(p, r + 2.0, 0, TAU, 14, Color(1, 1, 1, 0.5), 1.0)
	draw_circle(p, r, col)
	draw_arc(p, r, 0, TAU, 14, Color(0, 0, 0, 0.6), 1.0)
	if m == sim.hero:
		draw_arc(p, r + 2.5, 0, TAU, 20, Color(1.0, 0.82, 0.3), 2.0)
	if m.mounted:
		draw_arc(p, r * 0.55, 0, TAU, 10, Color(0, 0, 0, 0.35), 1.0)
	var f := m.facing
	match m.weapon:
		"polearm":
			draw_line(p + f * r * 0.3, p + f * (r + maxf(1.4 * zoom, 3.0)), Color(0.2, 0.15, 0.1), 1.5)
		"ranged":
			draw_arc(p + f * r * 0.6, r * 0.8, f.angle() - 1.2, f.angle() + 1.2, 8, Color(0.2, 0.15, 0.1), 1.5)
		_:
			draw_line(p + f * r * 0.5, p + f * (r + maxf(0.7 * zoom, 2.0)), Color(0.85, 0.85, 0.8), 2.0)
	if m.shield:
		var side := Vector2(-f.y, f.x)
		draw_line(p + side * r * 0.9 + f * r * 0.3, p + side * r * 0.9 - f * r * 0.3, Color(0.35, 0.25, 0.15), 2.5)


func _text(at: Vector2, s: String, col := Color(0.95, 0.92, 0.84), sz := 14) -> void:
	draw_string(_font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)


func _draw_hud() -> void:
	draw_rect(Rect2(8, 8, 330, 150), Color(0, 0, 0, 0.55))
	var y := 28.0
	for i in RTSim.GROUPS.size():
		var g: String = RTSim.GROUPS[i]
		var n := 0
		for m in sim.soldiers:
			if m.side == 0 and m.group == g and m.active():
				n += 1
		var o: Dictionary = sim.orders[0][g]
		var line := "%d %s: %d  — %s, %s%s%s" % [i + 1, GROUP_NAMES[g], n, o["order"], o["formation"],
			"" if o["fire"] else ", hold fire", ", skirmish" if o["skirmish"] else ""]
		_text(Vector2(16, y), line, Color(1, 0.85, 0.4) if g in selected else Color(0.95, 0.92, 0.84), 13)
		y += 18.0
	y += 6.0
	for s in 2:
		var w := clampf(sim.morale[s] / 100.0, 0.0, 1.0) * 200.0
		draw_rect(Rect2(16, y - 10, 200, 8), Color(0.2, 0.2, 0.2))
		draw_rect(Rect2(16, y - 10, w, 8), colours[s])
		var left: int = sim.groups[s].fit_count() - sim._active_count(s) # not on the field
		_text(Vector2(224, y - 2), "%s%s" % ["yours" if s == 0 else "theirs", "  (%d kept back)" % left if left > 0 else ""], Color(0.9, 0.9, 0.85), 12)
		y += 18.0
	var lab := PackedStringArray()
	for d in ["up", "left", "down", "right"]:
		lab.append(OS.get_keycode_string(DisplayServer.keyboard_get_label_from_physical(_key(keys[d]))))
	var help := "%s move · mouse aim · click strike · 1-4/0 groups · F1 move F2 follow F3 hold F4 charge · F5-F9 formations · F10 fire · F11 skirmish · Space pause · %s/%s speed · right-drag look · %s follow · Esc×2 retreat" % ["".join(lab),
		_label(keys["faster"]), _label(keys["slower"]), _label(keys["centre"])]
	_text(Vector2(12, size.y - 12), help, Color(0.85, 0.82, 0.74), 12)
	var lines: Array = sim.log.slice(maxi(0, sim.log.size() - 3))
	for i in lines.size():
		_text(Vector2(size.x - 520, 26 + i * 18), lines[i], Color(0.95, 0.92, 0.84), 13)
	if paused:
		_text(size * 0.5 - Vector2(40, 0), "Paused", Color(1, 1, 1), 24)
	if speed > 1.0:
		_text(Vector2(size.x * 0.5 - 20, 26), "×%d" % int(speed), Color(1, 0.85, 0.4), 18)
	if sim.state == "done":
		var w: int = sim.report["winner"]
		var msg := "You win the clash" if w == 0 else ("You lose the clash" if w == 1 else "Both sides draw off")
		draw_rect(Rect2(size * 0.5 - Vector2(220, 50), Vector2(440, 90)), Color(0, 0, 0, 0.7))
		_text(size * 0.5 - Vector2(200, 10), msg, Color(1, 0.85, 0.4), 28)
		_text(size * 0.5 - Vector2(200, -24), "You lost %d, they lost %d. Click to continue." % [sim.report["lost"][0], sim.report["lost"][1]], Color(0.95, 0.92, 0.84), 14)


## The whole field in a corner: the ground's colour, both sides' men as dots, the view.
func _draw_minimap() -> void:
	var w := 240.0
	var h := w * sim.field.y / sim.field.x
	var at := Vector2(size.x - w - 10.0, size.y - h - 30.0)
	var k := w / sim.field.x
	draw_rect(Rect2(at - Vector2(2, 2), Vector2(w + 4, h + 4)), Color(0, 0, 0, 0.6))
	if _mini == null:
		_mini = _minimap_image()
	draw_texture_rect(_mini, Rect2(at, Vector2(w, h)), false)
	for m in sim.soldiers:
		if m.active():
			draw_rect(Rect2(at + m.pos * k - Vector2(1, 1), Vector2(2, 2)), colours[m.side])
	if sim.hero != null and sim.hero.active():
		draw_circle(at + sim.hero.pos * k, 3.0, Color(1.0, 0.82, 0.3))
	var view := Rect2(at + (cam - size * 0.5 / zoom) * k, size / zoom * k)
	draw_rect(view.intersection(Rect2(at, Vector2(w, h))), Color(1, 1, 1, 0.8), false, 1.0)


var _mini: ImageTexture


## The minimap's ground: height shading, woods darker, marsh and water blue-green.
func _minimap_image() -> ImageTexture:
	var g := sim.ground
	var w := 240
	var h := int(w * sim.field.y / sim.field.x)
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var lo := INF
	var hi := -INF
	for v in g.height:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	var base := Color(String(g.spec.get("colour", "6f7d4a")))
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5) * sim.field.x / w
			var c := base.darkened(0.35 * (1.0 - (g.height_at(p) - lo) / maxf(1.0, hi - lo)))
			if g.wooded(p):
				c = c.darkened(0.45)
			if g.marshy(p):
				c = c.lerp(Color(0.3, 0.4, 0.38), 0.5)
			if g.river > 0 and g.water[g._idx(p)] > 0:
				c = Color(0.25, 0.4, 0.55) if g.deep(p) else Color(0.45, 0.55, 0.6)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)

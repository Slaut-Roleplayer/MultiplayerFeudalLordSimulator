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


func start(p_sim: RTSim, my_colour: Color, their_colour: Color) -> void:
	sim = p_sim
	colours = [my_colour, their_colour]
	keys = JSON.parse_string(FileAccess.get_file_as_string(CONTROLS))
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	_font = ThemeDB.fallback_font
	cam = sim.field * 0.5
	zoom = 0.75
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
		_acc += minf(delta, 0.1)
		while _acc >= STEP:
			_acc -= STEP
			var before := _living()
			sim.step(STEP)
			_note_fallen(before)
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


func to_world(p: Vector2) -> Vector2:
	return (p - size * 0.5) / zoom + cam


func to_screen(p: Vector2) -> Vector2:
	return (p - cam) * zoom + size * 0.5


# --- orders ------------------------------------------------------------------------

func _gui_input(e: InputEvent) -> void:
	if sim == null:
		return
	if e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = minf(3.0, zoom * 1.12)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = maxf(0.35, zoom / 1.12)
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
	var ground := Color(0.42, 0.47, 0.3) if sim.terrain.get("mounted", 1.0) >= 1.0 else Color(0.34, 0.38, 0.27)
	draw_rect(Rect2(to_screen(Vector2.ZERO), sim.field * zoom), ground)
	var rad := float(sim.r["radius"]) * zoom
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
		draw_line(p, p - v.normalized() * 7.0 * zoom, Color(0.15, 0.1, 0.05), 1.0)
	_draw_hud()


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
			draw_line(p + f * r * 0.3, p + f * (r + 12.0 * zoom), Color(0.2, 0.15, 0.1), 1.5)
		"ranged":
			draw_arc(p + f * r * 0.6, r * 0.8, f.angle() - 1.2, f.angle() + 1.2, 8, Color(0.2, 0.15, 0.1), 1.5)
		_:
			draw_line(p + f * r * 0.5, p + f * (r + 6.0 * zoom), Color(0.85, 0.85, 0.8), 2.0)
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
	var help := "%s move · mouse aim · click strike · 1-4/0 groups · F1 move F2 follow F3 hold F4 charge · F5-F9 formations · F10 fire · F11 skirmish · Space pause · Esc×2 retreat" % "".join(lab)
	_text(Vector2(12, size.y - 12), help, Color(0.85, 0.82, 0.74), 12)
	var lines: Array = sim.log.slice(maxi(0, sim.log.size() - 3))
	for i in lines.size():
		_text(Vector2(size.x - 520, 26 + i * 18), lines[i], Color(0.95, 0.92, 0.84), 13)
	if paused:
		_text(size * 0.5 - Vector2(40, 0), "Paused", Color(1, 1, 1), 24)
	if sim.state == "done":
		var w: int = sim.report["winner"]
		var msg := "You win the clash" if w == 0 else ("You lose the clash" if w == 1 else "Both sides draw off")
		draw_rect(Rect2(size * 0.5 - Vector2(220, 50), Vector2(440, 90)), Color(0, 0, 0, 0.7))
		_text(size * 0.5 - Vector2(200, 10), msg, Color(1, 0.85, 0.4), 28)
		_text(size * 0.5 - Vector2(200, -24), "You lost %d, they lost %d. Click to continue." % [sim.report["lost"][0], sim.report["lost"][1]], Color(0.95, 0.92, 0.84), 14)

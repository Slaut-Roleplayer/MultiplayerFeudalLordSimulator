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
##
## Two views (Tab switches): the battle map, a free view over the field for commanding (the
## movement keys and the right mouse button move the view; the hero stands and fights
## whoever comes at him, RTSim.hero_guard), and the combat view, locked on the hero, zoomed
## for his weapon (realtime.json view), where you fight him yourself. The orders work in both.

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
var _fallen: Array[Dictionary] = [] # {pos, side, man, at (battle time)}
var _men: MenSprites # the men as figures, when zoomed in
var _marks: Array[Dictionary] = [] # orders given: {pos, at (ms)}
var _escape_at := -100.0
var _over_at := -1.0
var _font: Font
var _vp: SubViewport # the field in 3D (FieldScene), seen from above by _eye, photographed
var _close: ImageTexture # zoomed in: a sharper photograph of the part of the field in view
var _close_rect := Rect2() # the field (metres) it shows
var _close_zoom := 0.0 # the zoom it was taken for
var _close_busy := false
var _eye: Camera3D
var _tiles := {} # Vector2i -> ImageTexture: the field photographed from above, tile by tile
var _ground_tiles := {} # the same without the trees (their shadows kept): the men walk under them
var _close_ground := false # the close-up was taken without the trees
var _field: FieldScene
var _tree_sprites := {} # model -> {tex, half (metres, at scale 1), off (its middle from its foot)}
var _trees: Array[Dictionary] = [] # {sprite, pos, angle, scale, radius}: drawn over the men
var _tree_grid := {} # Vector2i -> Array[int] (indices into _trees), cells view.trees.grid metres
var _aim_spot := RTSoldier.new() # where the hero aims his bow, for its range
var _tile := 600.0 # metres a tile covers
var _baked := false
var deploying := true # before the first unpause: groups are placed, not marched
var speed := 1.0 # time runs this many times faster (controls.json faster / slower)
var mode := "map" # "map": the battle map; "combat": the combat view, on the hero
var _zooms := {} # each view's own zoom
var _drag := false
## The combat view turns with the hero: he looks `look` (radians, the world's way), and the
## world is drawn turned by view_rot so that he always looks up the screen.
var look := 0.0
var view_rot := 0.0
var _aim_dist := 60.0 # how far ahead he aims (his bow)


func start(p_sim: RTSim, my_colour: Color, their_colour: Color) -> void:
	sim = p_sim
	colours = [my_colour, their_colour]
	keys = JSON.parse_string(FileAccess.get_file_as_string(CONTROLS))
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	_font = ThemeDB.fallback_font
	cam = sim._home(0, "infantry")
	paused = true # the battle opens with the deployment, on the battle map
	_zooms = {"map": float(sim.r["view"]["map_zoom"]), "combat": _weapon_zoom()}
	zoom = _zooms["map"]
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_sound_setup()
	_bake.call_deferred()
	grab_focus()


## The combat view's zoom for the hero's weapon (realtime.json view combat_zoom: pixels a
## metre), wider on horseback.
func _weapon_zoom() -> float:
	var v: Dictionary = sim.r["view"]
	var h := sim.hero
	if h == null:
		return float(v["map_zoom"])
	return float(v["combat_zoom"][h.weapon]) * (float(v["mounted"]) if h.mounted else 1.0)


func set_mode(m: String) -> void:
	if m == "combat" and (sim.hero == null or not sim.hero.active()):
		return
	if m == mode:
		return
	_zooms[mode] = zoom
	mode = m
	zoom = _zooms[mode]
	if m == "combat":
		look = sim.hero.facing.angle() # the world turns to where he faces
		_aim_dist = float(keys["mouse"]["aim_start"])
	if mode == "combat":
		cam = sim.hero.pos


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
	if not _baked: # still photographing the field
		queue_redraw()
		return
	_close_check()
	if mode == "combat" and (sim.hero == null or not sim.hero.active()):
		set_mode("map") # he has fallen (or fled): back to the battle map
	sim.hero_guard = mode == "map"
	if mode == "map":
		_pan(delta)
	if not paused:
		if mode == "combat":
			_read_hero()
		_acc += minf(delta, 0.1) * speed
		# no more than ~25 ms of a frame on the battle: at high speed time slows a little
		# rather than the picture stuttering
		var until := Time.get_ticks_usec() + 25000
		while _acc >= STEP and Time.get_ticks_usec() < until:
			_acc -= STEP
			sim.step(STEP)
		_acc = minf(_acc, STEP * 4.0)
	_sounds(delta)
	if mode == "combat":
		cam = cam.lerp(sim.hero.pos, minf(1.0, delta * 8.0))
	view_rot = -PI * 0.5 - look if mode == "combat" else 0.0
	if _men != null:
		_men.view_rot = view_rot
	_hold_mouse(mode == "combat" and not paused and sim.state != "done")
	queue_redraw()


## In the combat view the mouse is held (hidden, kept in the window): it turns him.
func _hold_mouse(on: bool) -> void:
	var want := Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != want:
		Input.mouse_mode = want


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _input(e: InputEvent) -> void:
	if sim == null or mode != "combat" or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if e is InputEventMouseMotion:
		var mc: Dictionary = keys["mouse"]
		look = wrapf(look + e.relative.x * float(mc["turn"]), -PI, PI)
		_aim_dist = clampf(_aim_dist - e.relative.y * float(mc["aim"]), float(mc["aim_near"]), float(mc["aim_far"]))


## Where an order given from the keyboard goes: the mouse on the battle map, where he aims in
## the combat view (the mouse is held there).
func _pointer() -> Vector2:
	if mode == "combat" and sim.hero != null:
		return sim.hero_aim
	return to_world(get_local_mouse_position())


## On the battle map the movement keys move the view (faster zoomed out).
func _pan(delta: float) -> void:
	var v := Vector2.ZERO
	if Input.is_physical_key_pressed(_key(keys["up"])):
		v.y -= 1
	if Input.is_physical_key_pressed(_key(keys["down"])):
		v.y += 1
	if Input.is_physical_key_pressed(_key(keys["left"])):
		v.x -= 1
	if Input.is_physical_key_pressed(_key(keys["right"])):
		v.x += 1
	if v != Vector2.ZERO:
		cam = (cam + v.normalized() * float(sim.r["view"]["pan"]) / zoom * delta).clamp(Vector2.ZERO, sim.field)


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
	# forward is up the screen, wherever he looks: left and right step sideways
	sim.hero_move = v.rotated(-view_rot)
	var reach := _aim_dist if sim.hero.weapon == "ranged" else 3.0
	sim.hero_aim = sim.hero.pos + Vector2.from_angle(look) * reach
	sim.hero_attack = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)


func _label(name: String) -> String:
	if name.length() <= 3 and name.begins_with("F") and name.substr(1).is_valid_int():
		return name # function keys don't move with the layout
	return OS.get_keycode_string(DisplayServer.keyboard_get_label_from_physical(_key(name)))


func to_world(p: Vector2) -> Vector2:
	return ((p - size * 0.5) / zoom).rotated(-view_rot) + cam


func to_screen(p: Vector2) -> Vector2:
	return (p - cam).rotated(view_rot) * zoom + size * 0.5


## The part of the field in view (all of it, the view turned or not).
func view_world() -> Rect2:
	var half := size.length() * 0.5 / zoom
	return Rect2(cam - Vector2.ONE * half, Vector2.ONE * half * 2.0)


# --- orders ------------------------------------------------------------------------

func _gui_input(e: InputEvent) -> void:
	if sim == null:
		return
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_RIGHT:
		_drag = e.pressed
		accept_event()
		return
	if e is InputEventMouseMotion and _drag:
		set_mode("map") # looking about is the battle map's
		cam -= e.relative / zoom
		cam = cam.clamp(Vector2.ZERO, sim.field)
		accept_event()
		return
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and _mini_rect().has_point(e.position):
		# a click on the minimap: look there
		set_mode("map")
		cam = (e.position - _mini_rect().position) / _mini_rect().size * sim.field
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
			if deploying and keys["orders"][name] == "move":
				var at := sim.deploy(0, selected, _pointer())
				_marks.append({"pos": at, "at": Time.get_ticks_msec()})
				return
			sim.order(0, selected, keys["orders"][name], _pointer())
			if keys["orders"][name] == "move":
				_marks.append({"pos": _pointer(), "at": Time.get_ticks_msec()})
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
	if k == _key(keys["view"]):
		set_mode("map" if mode == "combat" else "combat")
	elif k == _key(keys["pause"]):
		paused = not paused
		if deploying:
			deploying = false
			set_mode("combat") # the battle begins: into the fight
	elif k == _key(keys["faster"]):
		speed = minf(8.0, speed * 2.0)
	elif k == _key(keys["slower"]):
		speed = maxf(1.0, speed / 2.0)
	elif k == _key(keys["centre"]):
		if sim.hero != null and sim.hero.active():
			cam = sim.hero.pos
	elif k == _key(keys["rally"]):
		sim.rally()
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
	# the field, from its photographs
	if not _baked:
		var t := "Surveying the field..."
		_text(size * 0.5 - Vector2(80, 0), t, Color(1, 0.88, 0.5), 20)
		return
	# zoomed in, the men are figures, under the trees: the ground photographed without them
	var tiles: Dictionary = _ground_tiles if _figures() else _tiles
	var seen := view_world()
	for key: Vector2i in tiles:
		var at := Vector2(key) * _tile
		if Rect2(at, Vector2.ONE * _tile).intersects(seen):
			draw_set_transform(to_screen(at), view_rot)
			draw_texture_rect(tiles[key], Rect2(Vector2.ZERO, Vector2.ONE * _tile * zoom), false)
	draw_set_transform(Vector2.ZERO)
	if _close != null and zoom >= float(sim.r["photo"]["close_from"]) and _close_ground == _figures():
		draw_set_transform(to_screen(_close_rect.position), view_rot)
		draw_texture_rect(_close, Rect2(Vector2.ZERO, _close_rect.size * zoom), false)
		draw_set_transform(Vector2.ZERO)
	if sim.siege != null:
		_draw_siege()
	var rad := maxf(float(sim.r["radius"]) * zoom, 2.5) # men stay visible when zoomed out
	var figures := _figures()
	for f in _fallen:
		if figures and f.get("man") != null:
			_draw_fallen(f)
			continue
		if f.get("horse", false):
			continue # dead horses are drawn only as figures
		# the fallen lie where they fell, darkened, a stain under them
		var p := to_screen(f["pos"])
		draw_circle(p + Vector2(rad * 0.3, rad * 0.2), rad * 1.1, Color(0.3, 0.05, 0.03, 0.35))
		draw_circle(p, rad * 0.8, (colours[f["side"]] as Color).darkened(0.6))
	# spent arrows, stuck in the ground
	if zoom > 2.0:
		var view := view_world()
		for l in sim.landed:
			var q := Vector2(l.x, l.y)
			if view.has_point(q):
				var sp := to_screen(q)
				draw_line(sp, sp - Vector2.from_angle(l.z) * 0.5 * zoom, Color(0.25, 0.18, 0.1, 0.8), 1.0)
	_draw_marks()
	for m in sim.soldiers:
		if m.gone or not sim.seen(m):
			continue
		_draw_man(m, rad)
	if figures:
		_draw_trees()
	_draw_attack()
	for a in sim.arrows:
		# in flight: its shadow on the ground, the arrow raised by its height (as if seen a
		# little from the south)
		var p3: Vector3 = a["pos"]
		var v3: Vector3 = a["vel"]
		var g := to_screen(Vector2(p3.x, p3.y))
		var up := (p3.z - sim.ground.height_at(Vector2(p3.x, p3.y))) * zoom * 0.5
		var dir := Vector2(v3.x, v3.y - v3.z * 0.5).normalized()
		draw_circle(g, maxf(0.4 * zoom, 1.0), Color(0, 0, 0, 0.25))
		var p := g - Vector2(0, up)
		draw_line(p, p - dir * maxf(0.8 * zoom, 3.0), Color(0.15, 0.1, 0.05), 1.0)
	_draw_banners()
	_draw_hud()
	_draw_minimap()


## Zoomed in far enough to draw men as figures, not circles.
func _figures() -> bool:
	var sr: Dictionary = sim.r["view"]["sprites"]
	if zoom < float(sr["from"]):
		return false
	if _men == null:
		_men = MenSprites.new(sr)
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS # the figures shrink smoothly
	return true


## A fallen man, as he fell: the death row played once, then its last frame.
func _draw_fallen(f: Dictionary) -> void:
	var m: RTSoldier = f["man"]
	var p := to_screen(f["pos"])
	var t := sim.time - float(f["at"])
	var col: Color = colours[f["side"]]
	var dim := Color(0.8, 0.8, 0.8)
	if f.get("horse", false): # a horse killed under its rider (he fights on, on foot)
		_men.draw_horse(self, m, p, zoom, ["death", _men._once(t, 1.6)], dim, f["facing"])
		return
	_men.draw_man(self, m, p, zoom, ["death", _men._once(t, float(_men.meta["seconds"]["death"]))], col.darkened(0.4), dim)


func _draw_figure(m: RTSoldier) -> void:
	var p := to_screen(m.pos)
	var sr: Dictionary = sim.r["view"]["sprites"]
	var col: Color = colours[m.side]
	var tint := Color.WHITE
	if m.fleeing:
		col = col.lerp(Color(0.6, 0.6, 0.6), 0.5)
	if sim.time - m.hit_at < 0.25:
		tint = Color(1.6, 1.4, 1.3)
	var r := float(sr["disc"]) * zoom * (1.6 if m.mounted else 1.0)
	if m.side == 0 and m.group in selected and m != sim.hero:
		draw_arc(p, r + 2.0, 0, TAU, 20, Color(1, 1, 1, 0.5), 1.0)
	draw_circle(p, r, Color(col, float(sr["disc_alpha"])))
	if m == sim.hero:
		draw_arc(p, r + 2.5, 0, TAU, 28, Color(1.0, 0.82, 0.3), 2.0)
	if m.mounted:
		_men.draw_horse(self, m, p, zoom, _men.horse_pose(m, sim.time), tint)
	_men.draw_man(self, m, p, zoom, _men.pose_of(m, sim.time), col, tint)
	if m == sim.hero:
		var w := 26.0
		var top := p + Vector2(-w * 0.5, -r - 0.9 * zoom - 6.0)
		draw_rect(Rect2(top, Vector2(w, 4.0)), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(top, Vector2(w * clampf(m.hp / m.max_hp, 0.0, 1.0), 4.0)), Color(0.85, 0.2, 0.15))
		if m.mounted and m.horse_max_hp > 0.0: # his horse's life under his own
			draw_rect(Rect2(top + Vector2(0, 5), Vector2(w, 3.0)), Color(0, 0, 0, 0.6))
			draw_rect(Rect2(top + Vector2(0, 5), Vector2(w * clampf(m.horse_hp / m.horse_max_hp, 0.0, 1.0), 3.0)), Color(0.75, 0.55, 0.25))


func _draw_man(m: RTSoldier, rad: float) -> void:
	if _men != null and zoom >= float(sim.r["view"]["sprites"]["from"]):
		_draw_figure(m)
		return
	var p := to_screen(m.pos)
	var col: Color = colours[m.side]
	if m.fleeing:
		col = col.lerp(Color(0.6, 0.6, 0.6), 0.5)
	if m.stun > 0.0: # reeling from a charge
		col = col.darkened(0.35)
	if sim.time - m.hit_at < 0.25: # struck: a flash
		col = col.lerp(Color(1, 0.95, 0.85), 0.75)
	var r := rad * (1.35 if m.mounted else 1.0) * (1.25 if m == sim.hero else 1.0)
	if m.side == 0 and m.group in selected and m != sim.hero:
		draw_arc(p, r + 2.0, 0, TAU, 14, Color(1, 1, 1, 0.5), 1.0)
	draw_circle(p, r, col)
	draw_arc(p, r, 0, TAU, 14, Color(0, 0, 0, 0.6), 1.0)
	if m == sim.hero:
		draw_arc(p, r + 2.5, 0, TAU, 20, Color(1.0, 0.82, 0.3), 2.0)
		if sim.time - sim.swing_at < 0.15: # his swing
			var reach := (float(sim.r["weapons"][m.weapon]["reach"]) + 0.7) * zoom + r
			draw_arc(p, maxf(reach, r + 6.0), m.facing.angle() + view_rot - 1.0, m.facing.angle() + view_rot + 1.0, 12, Color(1, 1, 0.9, 0.8), 2.0)
		# his life, over his head
		var w := 26.0
		draw_rect(Rect2(p + Vector2(-w * 0.5, -r - 10.0), Vector2(w, 4.0)), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(p + Vector2(-w * 0.5, -r - 10.0), Vector2(w * clampf(m.hp / m.max_hp, 0.0, 1.0), 4.0)), Color(0.85, 0.2, 0.15))
	if m.mounted:
		draw_arc(p, r * 0.55, 0, TAU, 10, Color(0, 0, 0, 0.35), 1.0)
	var f := m.facing
	match m.weapon:
		"polearm":
			draw_line(p + f * r * 0.3, p + f * (r + maxf(1.4 * zoom, 3.0)), Color(0.2, 0.15, 0.1), 1.5)
		"ranged":
			draw_arc(p + f.rotated(view_rot) * r * 0.6, r * 0.8, f.angle() + view_rot - 1.2, f.angle() + view_rot + 1.2, 8, Color(0.2, 0.15, 0.1), 1.5)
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
	if sim.hero != null and sim.hero.active():
		var wait := float(sim.r["rally"]["cooldown"]) - (sim.time - sim.rally_at)
		_text(Vector2(16, y + 4), ("%s: rally your men" % _label(keys["rally"])) if wait <= 0.0 else "rally again in %d s" % ceili(wait), Color(1, 0.85, 0.4) if wait <= 0.0 else Color(0.7, 0.68, 0.6), 12)
	var lab := PackedStringArray()
	for d in ["up", "left", "down", "right"]:
		lab.append(OS.get_keycode_string(DisplayServer.keyboard_get_label_from_physical(_key(keys[d]))))
	var help: String
	if mode == "combat":
		help = "%s: battle map · %s move (sideways: left, right) · mouse: turn, bow range · click strike · 1-4/0 groups · F1 move F2 follow F3 hold F4 charge · F5-F9 formations · F10 fire · F11 skirmish · Space pause · %s/%s speed · %s rally · Esc×2 retreat" % [_label(keys["view"]), "".join(lab),
			_label(keys["faster"]), _label(keys["slower"]), _label(keys["rally"])]
	else:
		help = "%s: combat view · %s or right-drag: look about · %s: to you · 1-4/0 groups · F1 move F2 follow F3 hold F4 charge · F5-F9 formations · F10 fire · F11 skirmish · Space pause · %s/%s speed · %s rally · Esc×2 retreat" % [_label(keys["view"]), "".join(lab),
			_label(keys["centre"]), _label(keys["faster"]), _label(keys["slower"]), _label(keys["rally"])]
	var title := ("Combat view" if mode == "combat" else "Battle map") + ("   ×%d" % int(speed) if speed > 1.0 else "")
	var tw := _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	_text(Vector2(size.x * 0.5 - tw * 0.5, 26), title, Color(1, 0.88, 0.5), 16)
	_text(Vector2(12, size.y - 12), help, Color(0.85, 0.82, 0.74), 12)
	var lines: Array = sim.log.slice(maxi(0, sim.log.size() - 3))
	for i in lines.size():
		_text(Vector2(size.x - 520, 26 + i * 18), lines[i], Color(0.95, 0.92, 0.84), 13)
	if deploying:
		var t := "Deploy: pick a group (1-4, 0 all), point anywhere in your half and press %s to place it there. %s to begin." % [_label(_order_key("move")), _label(keys["pause"])]
		var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		draw_rect(Rect2(Vector2(size.x * 0.5 - w * 0.5 - 10, 54), Vector2(w + 20, 28)), Color(0, 0, 0, 0.65))
		_text(Vector2(size.x * 0.5 - w * 0.5, 74), t, Color(1, 0.88, 0.5), 15)
		# the half he may deploy in
		var edge := to_screen(Vector2(sim.field.x * 0.5 - float(sim.r["deploy_margin"]), 0)).x
		draw_line(Vector2(edge, 0), Vector2(edge, size.y), Color(1, 0.9, 0.5, 0.5), 2.0)
	elif paused:
		_text(Vector2(size.x * 0.5 - 40, 80), "Paused", Color(1, 1, 1), 24)
	if sim.state == "done":
		var w: int = sim.report["winner"]
		var msg := "You win the clash" if w == 0 else ("You lose the clash" if w == 1 else "Both sides draw off")
		draw_rect(Rect2(size * 0.5 - Vector2(220, 50), Vector2(440, 90)), Color(0, 0, 0, 0.7))
		_text(size * 0.5 - Vector2(200, 10), msg, Color(1, 0.85, 0.4), 28)
		_text(size * 0.5 - Vector2(200, -24), "You lost %d, they lost %d. Click to continue." % [sim.report["lost"][0], sim.report["lost"][1]], Color(0.95, 0.92, 0.84), 14)


## The whole field in a corner: the ground's colour, both sides' men as dots, the view.
func _mini_rect() -> Rect2:
	var w := 240.0
	var h := w * sim.field.y / sim.field.x
	return Rect2(Vector2(size.x - w - 10.0, size.y - h - 30.0), Vector2(w, h))


func _draw_minimap() -> void:
	var mr := _mini_rect()
	var w := mr.size.x
	var h := mr.size.y
	var at := mr.position
	var k := w / sim.field.x
	draw_rect(Rect2(at - Vector2(2, 2), Vector2(w + 4, h + 4)), Color(0, 0, 0, 0.6))
	if _mini == null:
		_mini = _minimap_image()
	draw_texture_rect(_mini, Rect2(at, Vector2(w, h)), false)
	for m in sim.soldiers:
		if m.active() and sim.seen(m):
			draw_rect(Rect2(at + m.pos * k - Vector2(1, 1), Vector2(2, 2)), colours[m.side])
	if sim.hero != null and sim.hero.active():
		draw_circle(at + sim.hero.pos * k, 3.0, Color(1.0, 0.82, 0.3))
	var view := Rect2(at + (cam - size * 0.5 / zoom) * k, size / zoom * k)
	draw_rect(view.intersection(Rect2(at, Vector2(w, h))), Color(1, 1, 1, 0.8), false, 1.0)


var _mini: ImageTexture


## The minimap's ground (BattleTerrain.preview).
func _minimap_image() -> ImageTexture:
	return sim.ground.preview(240)


## Where the player last sent his men: a ring that fades.
func _draw_marks() -> void:
	var now := Time.get_ticks_msec()
	for mk in _marks.duplicate():
		var age := (now - int(mk["at"])) / 1500.0
		if age >= 1.0:
			_marks.erase(mk)
			continue
		var p := to_screen(mk["pos"])
		draw_arc(p, 10.0 + age * 14.0, 0, TAU, 24, Color(1, 0.9, 0.5, 1.0 - age), 2.0)


## What the assault has done to the defences since the field was photographed: gates broken,
## gaps cut, ladders raised.
func _draw_siege() -> void:
	var sf := sim.siege
	for g in sf.gates:
		if not g["open"]:
			continue
		var n: Vector2 = g["n"]
		var along := Vector2(-n.y, n.x) * float(g["width"]) * 0.5
		var depth := n * (float(sf.rings[int(g["ring"])]["thick"]) * 0.5 + 0.6)
		var c: Vector2 = g["pos"]
		var q := PackedVector2Array([to_screen(c - along - depth), to_screen(c + along - depth), to_screen(c + along + depth), to_screen(c - along + depth)])
		draw_colored_polygon(q, Color(0.16, 0.12, 0.08, 0.9))
		# the broken leaves
		draw_line(to_screen(c - along + depth), to_screen(c - along * 0.2 + depth * 2.2), Color(0.35, 0.24, 0.14), maxf(1.5, 0.4 * zoom))
		draw_line(to_screen(c + along + depth), to_screen(c + along * 0.3 + depth * 2.0), Color(0.35, 0.24, 0.14), maxf(1.5, 0.4 * zoom))
	for gp in sf.gaps:
		var hit := false
		for g in sf.gates:
			if (g["pos"] as Vector2) == gp["pos"]:
				hit = true
		if hit:
			continue
		draw_circle(to_screen(gp["pos"]), maxf(3.0, 2.0 * zoom), Color(0.2, 0.15, 0.1, 0.85))
	for l in sf.ladders:
		var a: Vector2 = l["out"]
		var b: Vector2 = l["in"]
		var side := (b - a).normalized().orthogonal() * 0.3
		var col := Color(0.55, 0.4, 0.2)
		var w := maxf(1.0, 0.12 * zoom)
		draw_line(to_screen(a + side), to_screen(b + side), col, w)
		draw_line(to_screen(a - side), to_screen(b - side), col, w)
		for k in 4:
			var t := (k + 0.5) / 4.0
			draw_line(to_screen(a.lerp(b, t) + side), to_screen(a.lerp(b, t) - side), col, w)


## Each group's name and strength over it, for both sides (readable zoomed out).
func _draw_banners() -> void:
	const SHORT := {"infantry": "Infantry", "cavalry": "Riders", "missile": "Archers", "missile_cavalry": "Horse archers"}
	for s in 2:
		for gr in RTSim.GROUPS:
			var gi := sim.group_info(s, gr)
			if int(gi["men"]) == 0:
				continue
			var shown := 0
			for m in sim.soldiers:
				if m.side == s and m.group == gr and m.active() and sim.seen(m):
					shown += 1
			if shown == 0:
				continue # an enemy group nobody sees
			# yours under your groups, theirs over theirs, so they don't cover each other
			var p := to_screen(gi["centre"]) + Vector2(0, maxf(26.0, 9.0 * zoom) if s == 0 else -maxf(18.0, 8.0 * zoom))
			if p.x < -50 or p.y < -20 or p.x > size.x + 50 or p.y > size.y + 20:
				continue
			var running := 0
			for m in sim.soldiers:
				if m.side == s and m.group == gr and m.fleeing and not m.gone:
					running += 1
			var t := "%s %d%s" % [SHORT[gr], gi["men"] if s == 0 else shown, (" (%d running)" % running) if running > 0 else ""]
			var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			var col: Color = colours[s]
			draw_rect(Rect2(p - Vector2(w * 0.5 + 4, 12), Vector2(w + 8, 16)), Color(col.r * 0.4, col.g * 0.4, col.b * 0.4, 0.75))
			_text(p - Vector2(w * 0.5, 0), t, Color(0.95, 0.92, 0.84), 12)


func _order_key(what: String) -> String:
	for name in keys["orders"]:
		if keys["orders"][name] == what:
			return name
	return "F1"


## The field in 3D (FieldScene, Terrain3D) photographed from straight above, tile by tile,
## once: drawing the photographs costs the same at any zoom, where the trees themselves
## (thousands of them) would not.
func _bake() -> void:
	var ph: Dictionary = sim.r["photo"]
	_tile = float(ph["tile"])
	var px := int(ph["pixels"])
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.size = Vector2i(px, px)
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	_field = FieldScene.build(sim.ground)
	_vp.add_child(_field)
	_eye = Camera3D.new()
	_eye.projection = Camera3D.PROJECTION_ORTHOGONAL
	_eye.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_eye.far = 3000.0
	_eye.size = _tile
	_vp.add_child(_eye)
	_eye.current = true
	var nx := int(ceil(sim.field.x / _tile))
	var ny := int(ceil(sim.field.y / _tile))
	# with the trees, then the ground under them (the trees' shadows still on it)
	for with_trees in [true, false]:
		_field.trees_seen(with_trees)
		for ty in ny:
			for tx in nx:
				_eye.position = Vector3((tx + 0.5) * _tile, 1500.0, (ty + 0.5) * _tile)
				for i in 3:
					await get_tree().process_frame
				await RenderingServer.frame_post_draw
				var img := _vp.get_texture().get_image()
				img.convert(Image.FORMAT_RGB8)
				img.generate_mipmaps()
				(_tiles if with_trees else _ground_tiles)[Vector2i(tx, ty)] = ImageTexture.create_from_image(img)
	await _bake_trees()
	# kept, idle, for the close-ups
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_baked = true


## Zoomed in past photo close_from, the tiles are too coarse: the part of the field in view
## (and close_margin of it about) is photographed again at the screen's own sharpness (at most
## close_pixels across), and again when the view leaves it or the zoom changes much.
func _close_check() -> void:
	var ph: Dictionary = sim.r["photo"]
	if _close_busy or zoom < float(ph["close_from"]):
		return
	var view := view_world()
	if _close != null and _close_rect.encloses(view) and absf(log(zoom / _close_zoom)) < 0.35 and _close_ground == _figures():
		return
	_close_shot(view.grow_individual(view.size.x * float(ph["close_margin"]), view.size.y * float(ph["close_margin"]), view.size.x * float(ph["close_margin"]), view.size.y * float(ph["close_margin"])))


func _close_shot(area: Rect2) -> void:
	_close_busy = true
	var most := float(sim.r["photo"]["close_pixels"])
	var z := minf(zoom, most / maxf(area.size.x, area.size.y))
	_vp.size = Vector2i(maxi(16, int(area.size.x * z)), maxi(16, int(area.size.y * z)))
	_eye.size = area.size.y # an orthographic camera's size is the height it sees
	var c := area.get_center()
	_eye.position = Vector3(c.x, 1500.0, c.y)
	var ground_only := _figures()
	_field.trees_seen(not ground_only)
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for i in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := _vp.get_texture().get_image()
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	img.convert(Image.FORMAT_RGB8)
	img.generate_mipmaps()
	_close = ImageTexture.create_from_image(img)
	_close_ground = ground_only
	_close_rect = area
	_close_zoom = zoom
	_close_busy = false


## Each kind of tree on the field photographed alone from straight above, in the field's
## light, cut out (view.trees.pixels_per_metre); then where every tree stands, in a grid.
func _bake_trees() -> void:
	var tr: Dictionary = sim.r["view"]["trees"]
	var ppm := float(tr["pixels_per_metre"])
	var svp := SubViewport.new()
	svp.own_world_3d = true
	svp.transparent_bg = true
	svp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(svp)
	FieldScene.light(svp, false)
	var eye := Camera3D.new()
	eye.projection = Camera3D.PROJECTION_ORTHOGONAL
	eye.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	eye.far = 500.0
	svp.add_child(eye)
	eye.current = true
	for t in _field.trees_out:
		if _tree_sprites.has(t["model"]):
			continue
		var model: Node3D = (load(FieldScene.NATURE + String(t["model"]) + ".gltf") as PackedScene).instantiate()
		svp.add_child(model)
		var box := AABB()
		var first := true
		for mi in model.find_children("*", "MeshInstance3D", true, false):
			var a: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
			box = a if first else box.merge(a)
			first = false
		var side := maxf(box.size.x, box.size.z) * 1.04
		var px := clampi(int(side * ppm), 16, 1024)
		svp.size = Vector2i(px, px)
		eye.size = side
		eye.position = Vector3(box.get_center().x, box.end.y + 50.0, box.get_center().z)
		for i in 3:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := svp.get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		img.generate_mipmaps()
		_tree_sprites[t["model"]] = {"tex": ImageTexture.create_from_image(img), "half": side * 0.5, "off": Vector2(box.get_center().x, box.get_center().z), "crown": maxf(box.size.x, box.size.z) * 0.5}
		model.queue_free()
	svp.queue_free()
	var cell := float(tr["grid"])
	for t in _field.trees_out:
		var sp: Dictionary = _tree_sprites[t["model"]]
		var sc := float(t["scale"])
		# the middle of its crown: its foot, plus the model's own offset turned and scaled
		var mid: Vector2 = t["pos"] + (sp["off"] as Vector2).rotated(-float(t["angle"])) * sc
		_trees.append({"sprite": sp, "pos": mid, "angle": float(t["angle"]), "scale": sc, "radius": float(sp["crown"]) * sc})
		var k := Vector2i(int(mid.x / cell), int(mid.y / cell))
		if not _tree_grid.has(k):
			_tree_grid[k] = []
		_tree_grid[k].append(_trees.size() - 1)


## The trees over the men, those with men under them (any man shown) see-through
## (view.trees.fade; under: how near his crown's middle a man must stand, of its radius).
func _draw_trees() -> void:
	if _trees.is_empty():
		return
	var tr: Dictionary = sim.r["view"]["trees"]
	var cell := float(tr["grid"])
	var under := float(tr["under"])
	var view := view_world().grow(12.0)
	var faded := {}
	for m in sim.soldiers:
		if m.gone or not m.alive or not view.has_point(m.pos) or not sim.seen(m):
			continue
		var c := Vector2i(int(m.pos.x / cell), int(m.pos.y / cell))
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for i: int in _tree_grid.get(c + Vector2i(dx, dy), []):
					var t: Dictionary = _trees[i]
					if m.pos.distance_to(t["pos"]) < float(t["radius"]) * under:
						faded[i] = true
	var c0 := Vector2i(int(view.position.x / cell), int(view.position.y / cell))
	var c1 := Vector2i(int(view.end.x / cell), int(view.end.y / cell))
	var seen := Color(1, 1, 1, 1.0 - float(tr["fade"]))
	for x in range(c0.x, c1.x + 1):
		for y in range(c0.y, c1.y + 1):
			for i: int in _tree_grid.get(Vector2i(x, y), []):
				var t: Dictionary = _trees[i]
				var sp: Dictionary = t["sprite"]
				var half := float(sp["half"]) * float(t["scale"]) * zoom
				draw_set_transform(to_screen(t["pos"]), view_rot - float(t["angle"]))
				draw_texture_rect(sp["tex"], Rect2(-Vector2.ONE * half, Vector2.ONE * half * 2.0), false, seen if faded.has(i) else Color.WHITE)
	draw_set_transform(Vector2.ZERO)


## In the combat view, where the hero's blow will land: his swing's reach and arc (bright as
## he swings, dim while he readies the next), the enemy it would strike ringed; with a bow,
## where he aims, white within his range, red beyond it.
func _draw_attack() -> void:
	var h := sim.hero
	if mode != "combat" or h == null or not h.alive or h.gone:
		return
	var p := to_screen(h.pos)
	if h.weapon == "ranged" and h.ammo > 0:
		_aim_spot.pos = sim.hero_aim
		var ok := sim.hero_aim.distance_to(h.pos) <= sim.range_of(h, _aim_spot)
		var col := Color(1, 1, 1, 0.7) if ok else Color(1, 0.3, 0.25, 0.7)
		var q := to_screen(sim.hero_aim)
		draw_line(p, q, Color(col, 0.25), 1.0)
		draw_arc(q, maxf(1.5 * zoom, 6.0), 0, TAU, 24, col, 1.5)
		return
	var reach := sim.swing_reach(h) * zoom
	var fa := h.facing.angle() + view_rot
	var arc := RTSim.SWING_ARC
	var pts := PackedVector2Array([p])
	for i in 17:
		pts.append(p + Vector2.from_angle(fa - arc + arc * 2.0 * i / 16.0) * reach)
	var swinging := sim.time - sim.swing_at < 0.15
	var ready := h.cooldown <= 0.0
	draw_colored_polygon(pts, Color(1, 0.95, 0.75, 0.3 if swinging else (0.12 if ready else 0.06)))
	draw_arc(p, reach, fa - arc, fa + arc, 16, Color(1, 0.95, 0.75, 0.7 if ready else 0.3), 1.5)
	draw_line(p, pts[1], Color(1, 0.95, 0.75, 0.35), 1.0)
	draw_line(p, pts[pts.size() - 1], Color(1, 0.95, 0.75, 0.35), 1.0)
	var t := sim.swing_target(h)
	if t != null:
		var rr := (sim.half_box(t).x if t.mounted else 0.45) * zoom
		draw_arc(to_screen(t.pos), maxf(rr, 5.0), 0, TAU, 24, Color(1, 0.85, 0.3, 0.9), 2.0)


# --- sound -------------------------------------------------------------------------------

const SOUND := "res://assets/battle/sound/"
var _players: Array[AudioStreamPlayer] = []
var _hooves: AudioStreamPlayer
var _sfx := {} # name -> AudioStream
var _last := {} # kind -> ms it last sounded
var _shots_window := 0.0
var _shots := 0


func _sound_setup() -> void:
	for n in ["clash_0", "clash_1", "clash_2", "thud_0", "thud_1", "thud_2", "volley", "arrows", "hooves", "cry"]:
		_sfx[n] = load(SOUND + n + ".wav")
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.volume_db = -8.0
		add_child(p)
		_players.append(p)
	_hooves = AudioStreamPlayer.new()
	_hooves.stream = _sfx["hooves"]
	_hooves.volume_db = -10.0
	add_child(_hooves)


func _play(name: String, every_ms: int, db := -8.0, pitch := 1.0) -> void:
	var now := Time.get_ticks_msec()
	var kind := name.get_slice("_", 0)
	if now - int(_last.get(kind, -100000)) < every_ms:
		return
	_last[kind] = now
	for p in _players:
		if not p.playing:
			p.stream = _sfx[name]
			p.volume_db = db
			p.pitch_scale = pitch * randf_range(0.92, 1.08)
			p.play()
			return


## What the battle did since the last frame, heard if it happened in view.
func _sounds(delta: float) -> void:
	var view := view_world().grow(30.0)
	var near := 0.0
	for e in sim.events:
		if e["kind"] == "fall":
			_fallen.append({"pos": e["pos"], "side": e["side"], "man": e.get("man"), "at": sim.time})
			continue
		if e["kind"] == "horse_fall":
			# under the men: dead horses first
			_fallen.push_front({"pos": e["pos"], "side": e["side"], "man": e["man"], "at": sim.time, "horse": true, "facing": e["facing"]})
			continue
		if not view.has_point(e["pos"]):
			continue
		match e["kind"]:
			"hit":
				_play("clash_%d" % randi_range(0, 2), 70, -9.0)
			"block":
				_play("thud_%d" % randi_range(0, 2), 90, -7.0)
			"charge":
				_play("thud_%d" % randi_range(0, 2), 60, -3.0, 0.7)
			"shot":
				_shots += 1
			"run_in":
				_play("cry", 2500, -6.0, 0.9 if e.get("mounted", false) else 1.0)
	sim.events.clear()
	# a volley: many shots in a moment; its arrows whistle in a little after
	_shots_window += delta
	if _shots_window > 0.6:
		if _shots >= 5:
			_play("volley", 1200, -6.0)
			get_tree().create_timer(1.2).timeout.connect(func() -> void: _play("arrows", 1500, -9.0))
		_shots = 0
		_shots_window = 0.0
	# riders at the gallop in view: hooves
	var galloping := 0
	for m in sim.soldiers:
		if m.mounted and m.active() and m.vel.length() > 5.0 and view.has_point(m.pos):
			galloping += 1
	if galloping >= 4 and not _hooves.playing and not paused:
		_hooves.play()
	elif (galloping < 4 or paused) and _hooves.playing:
		_hooves.stop()

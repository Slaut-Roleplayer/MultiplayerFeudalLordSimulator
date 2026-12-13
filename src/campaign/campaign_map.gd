extends Node2D
## The campaign map: the world, its settlements, your warband, and the clock.
##
## Controls: left click to travel (to a point or a settlement), right or middle drag
## to pan, wheel to zoom, WASD/arrows to pan, Space to pause, 1/2/3 for speed.
##
## Command-line options (after "--"), for automated checks:
##   --zoom=Z  --at=SETTLEMENT_ID  --goto=SETTLEMENT_ID  --hours=H  --screenshot=PATH
##   --xp=N (give the player experience)  --sheet (open the character sheet)  --party (the party screen)  --spares (put some spare gear in the player's inventory)
##   --meet (meet the nearest caravan)  --fight (and attack it)  --market=SETTLEMENT_ID
##   --strong=N (add N warriors before fighting)  --rounds=N (play N steps of the battle)
##   --event=ID (open an event)  --besiege=SETTLEMENT_ID [--days=N] (lay siege, N days on)
##   --tavern=ID (open the tavern of a settlement)
##   --fight --rt=SECONDS (the real-time battle, after that many seconds)  [--combat (in the combat view)]

## Game hours per real second: Normal about 96 s a day, Fast about 53 s, Fastest about 34 s.
const SPEEDS := [0.0, 0.25, 0.45, 0.7]
const SPEED_NAMES := ["Paused", "Normal", "Fast", "Fastest"]
const MIN_ZOOM := 0.22
const MAX_ZOOM := 8.0 # the map is painted live, so it stays sharp this close
const BG := Color("1b1815")
const PANEL := Color(0.16, 0.14, 0.12, 0.94)
const TEXT := Color("efe3c8")
const MUTED := Color("a99a80")
const START_FACTION := "torc"
const PLAYER_ARMS := "plain.sa.or.chevron.or.mullet.3.ar"
const MEET_HEXES := 0.7 # how close two groups must be to meet
const DAY_EVENT_CHANCE := 0.3 # a night with something happening
const ARRIVE_EVENT_CHANCE := 0.4

var world: WorldData
var _zoom_to := -1.0 # the wheel's zoom, which the view glides to (about _zoom_about, on screen)
var _zoom_about := Vector2.ZERO
var sim: WorldSim
var camera: Camera2D
var layer: SettlementLayer
var group_layer: GroupLayer
var road_layer: RoadLayer
var river_layer: RiverLayer
var party: PartyToken
var player: Hero
var player_group: Group
var party_panel: PartyPanel
var event_panel: EventPanel
var battle_choice: BattleChoice
var hud: CanvasLayer
var rt_view: RTView
var rt_battle: RTBattle # the real-time battle under way, fought in clashes
var clash_panel: ClashPanel
var events: CampaignEvents
var journal: Array[String] = [] # what happened to the band, latest last
var _event_fight := {} # the fight an event started: its on_win / on_loss
var _pending_event := {}
var _foe: Group # who the player is fighting
var encounter: EncounterPanel
var loot_panel: LootPanel
var siege_panel: SiegePanel
var _siege_assault := -1 # the settlement whose defences the battle being fought is an assault on
var battle_screen: BattleScreen
var market_panel: MarketPanel
var here := {} # the settlement we are in, if any
var market_button: Button
var attack_button: Button
var tavern_button: Button
var tavern_panel: TavernPanel
var quests: QuestBoard
var pursuit: Group # the group we are marching after
var _pursuit_hours := 0.0
var sheet: CharacterSheet
var map_size := Vector2.ZERO
var hours := 8.0 # day 1, 08:00
var speed := 0
var _last_speed := 1

# HUD
var date_label: Label
var speed_buttons: Array[Button] = []
var status_label: Label
var info_panel: PanelContainer
var info_title: Label
var info_body: RichTextLabel


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color("27485f"))
	world = WorldData.load_default()

	var map := MapLayer.new()
	add_child(map)
	map.setup(world)
	map_size = world.map_size
	var symbols := SymbolLayer.new()
	add_child(symbols)
	symbols.setup(world)
	var rivers := RiverLayer.new()
	add_child(rivers)
	rivers.setup(world, map)
	river_layer = rivers

	layer = SettlementLayer.new()
	layer.world = world
	add_child(layer)

	sim = WorldSim.new()
	sim.setup(world)
	road_layer = RoadLayer.new()
	road_layer.sim = sim
	add_child(road_layer)
	move_child(road_layer, rivers.get_index() + 1) # above map and rivers, below the settlements
	group_layer = GroupLayer.new()
	group_layer.sim = sim
	add_child(group_layer)

	player = Hero.new()
	player.id = 1
	player.name = "Wanderer"
	player.traits = Traits.roll(sim.rng) # rolled for now
	player.culture = START_FACTION
	player_group = Group.new()
	player_group.id = 1
	player_group.kind = "party"
	player_group.name = "Your warband"
	player_group.faction = START_FACTION
	sim.player_group = player_group
	sim.add_character(player)
	sim.place(player, player_group, true)
	player.equipment["clothes"] = UnitDB.clothes(0)
	player_group.gold = float(CharacterRules.get_shared().data["start"]["gold"])
	player_group.cargo = sim.db.zeros()
	player_group.basis = sim.db.zeros()
	player_group.morale = float(Upkeep.rules()["start_morale"])
	player_group.cargo[sim.db.index["grain"]] = 12.0 # a couple of weeks' bread for a small band
	player_group.cargo[sim.db.index["fish"]] = 4.0
	var start_rng := RandomNumberGenerator.new()
	start_rng.seed = 42
	sim.units.raise_into(player_group, start_rng, START_FACTION, "peasants", 6, Gender.troop_women(world, ""))
	events = CampaignEvents.new()
	events.setup(sim, player_group, player, sim.rng)
	var qc := QuestContext.new()
	qc.sim = sim
	qc.player = player
	qc.band = player_group
	qc.rng = sim.rng
	qc.log_line = func(line: String) -> void:
		journal.append(line)
		status_label.text = line
	quests = QuestBoard.new()
	quests.setup(qc)
	party = PartyToken.new()
	party.world = world
	party.arms = CoatOfArms.from_code(PLAYER_ARMS)
	party.arrived.connect(_on_arrived)
	add_child(party)
	_on_player_changed()

	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()

	_build_hud()

	var start := world.capital_of(START_FACTION)
	party.position = start.get("pos", map_size * 0.5) + Vector2(14, 10)
	camera.position = party.position
	_set_zoom(0.55)
	_set_speed(0)
	_refresh_date()
	status_label.text = "Near %s. Click anywhere to march." % start.get("name", "the coast")

	await _run_cli()


func _process(delta: float) -> void:
	_keyboard_pan(delta)
	_zoom_glide(delta)
	if speed > 0:
		var dh: float = delta * SPEEDS[speed]
		var before := int(hours / 24.0)
		hours += dh
		if int(hours / 24.0) != before:
			_player_day()
		party.advance(dh)
		sim.player_pos = party.position
		sim.advance(dh)
		player_group.pos = party.position
		quests.advance()
		_siege_news()
		_follow(dh)
		group_layer.queue_redraw()
		if group_layer.hovered != null:
			_show_group(group_layer.hovered)
		_refresh_date()


# --- Input -------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				_zoom_wheel(1.15, event.position)
			MOUSE_BUTTON_WHEEL_DOWN:
				_zoom_wheel(1.0 / 1.15, event.position)
			MOUSE_BUTTON_LEFT:
				_travel_to(get_global_mouse_position())
	elif event is InputEventMouseMotion:
		if event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			camera.position -= event.relative / camera.zoom.x
			_clamp_camera()
		var g := group_layer.pick(get_global_mouse_position())
		if g != group_layer.hovered:
			group_layer.hovered = g
			group_layer.queue_redraw()
		if g != null:
			layer.set_hovered({})
			_show_group(g)
		else:
			var s := layer.pick(get_global_mouse_position())
			layer.set_hovered(s)
			_show_info(s if not s.is_empty() else layer.selected)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				_set_speed(0 if speed > 0 else _last_speed)
			KEY_1:
				_set_speed(1)
			KEY_2:
				_set_speed(2)
			KEY_3:
				_set_speed(3)
			KEY_F:
				camera.position = party.position
			KEY_C:
				_toggle_sheet()
			KEY_P:
				_toggle_party()
			KEY_G:
				road_layer.show_grid = not road_layer.show_grid
				_update_view_rect()
				status_label.text = "Hex grid shown (zoom in to see it)." if road_layer.show_grid else ""
			KEY_T:
				road_layer.show_traffic = not road_layer.show_traffic
				status_label.text = "Traffic shown: amber where groups travel, blue where they ford rivers." if road_layer.show_traffic else ""


func _keyboard_pan(delta: float) -> void:
	var v := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		v.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		v.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		v.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		v.y += 1
	if v != Vector2.ZERO:
		camera.position += v.normalized() * 700.0 * delta / camera.zoom.x
		_clamp_camera()


func _open_market() -> void:
	if not here.is_empty():
		market_panel.open(sim, player_group, here)


## At a settlement: its levy is called and fights with its garrison; if none are left
## standing, it lies open.
func _attack_village() -> void:
	var g: Group = sim.garrisons.get(here.get("id", -1))
	if g == null:
		return
	var m := sim.market_of(here["id"])
	if Sieges.walled(m):
		# behind defences: a siege (camp, works, hunger), and the assault when you choose
		var s := Sieges.of(sim, m.id)
		if s.is_empty():
			player_group.pos = party.position
			Sieges.start(sim, m, player_group)
			status_label.text = "You lay siege to %s." % m.settlement["name"]
			_set_here(here)
		elif int(s["by"]) != player_group.id:
			status_label.text = "%s is already besieged by others." % m.settlement["name"]
			return
		siege_panel.open(sim, player_group, m.id)
		return
	Population.call_levy(sim, sim.market_of(here["id"])) # they go home at midnight
	if g.fit_count() == 0:
		loot_panel.open(sim, player_group, g, sim.loot_of(g, true))
	else:
		_attack(g)


## What can be done at the settlement we are in.
func _set_here(s: Dictionary) -> void:
	here = s
	var open := not s.is_empty() and not bool(s.get("ruin", false))
	market_button.disabled = not open
	attack_button.visible = open and sim.garrisons.has(s["id"])
	tavern_button.visible = open
	if open:
		tavern_button.text = QuestLib.tavern_name(sim.market_of(s["id"]).culture).capitalize()
	if attack_button.visible:
		var walled := Sieges.walled(sim.market_of(s["id"]))
		var mine := int(Sieges.of(sim, s["id"]).get("by", -1)) == player_group.id
		attack_button.text = ("Siege of %s" if mine else ("Besiege %s" if walled else "Attack %s")) % s["name"]


func _travel_to(point: Vector2) -> void:
	_set_here({})
	market_panel.visible = false
	var g := group_layer.pick(point)
	if g != null:
		pursuit = g
		_pursuit_hours = 0.0
		party.go_to(g.pos)
		status_label.text = "Marching after %s." % g.name
		if speed == 0:
			_set_speed(_last_speed)
		return
	pursuit = null
	var s := layer.pick(point)
	var dest: Vector2 = s["pos"] if not s.is_empty() else point
	if not party.go_to(dest, s):
		status_label.text = "No way to get there over land."
		return
	layer.set_selected(s)
	status_label.text = "Marching to %s." % (s["name"] if not s.is_empty() else "the marked spot")
	if speed == 0:
		_set_speed(_last_speed)


func _on_arrived(target: Dictionary) -> void:
	if pursuit != null:
		return # still chasing: _follow sets the next leg
	if target.is_empty():
		status_label.text = "Arrived. The warband makes camp."
	else:
		status_label.text = "Arrived at %s." % target["name"]
		_set_here(target)
		quests.arrived(target["id"])
		layer.set_selected(target)
		_update_context()
		_offer_event(events.draw("arrive", ARRIVE_EVENT_CHANCE))
		_show_info(target)
	_set_speed(0)


# --- Camera ------------------------------------------------------------------

## A turn of the wheel: zoom a step further, gliding there (_zoom_glide), about the mouse.
func _zoom_wheel(factor: float, screen_pos: Vector2) -> void:
	var from := _zoom_to if _zoom_to > 0.0 else camera.zoom.x
	_zoom_to = clampf(from * factor, MIN_ZOOM, MAX_ZOOM)
	_zoom_about = screen_pos


## The zoom eases toward the wheel's, a good part of the way each frame (a fifth of a second
## to get nearly there), keeping the point under the mouse where it is.
func _zoom_glide(delta: float) -> void:
	if _zoom_to < 0.0:
		return
	var z := camera.zoom.x
	var k := 1.0 - exp(-delta * 14.0)
	var nz := exp(lerpf(log(z), log(_zoom_to), k))
	if absf(log(nz / _zoom_to)) < 0.002:
		nz = _zoom_to
		_zoom_to = -1.0
	_zoom_at(nz / z, _zoom_about)


func _zoom_at(factor: float, screen_pos: Vector2) -> void:
	var half := get_viewport_rect().size * 0.5
	var before := camera.position + (screen_pos - half) / camera.zoom.x
	_set_zoom(camera.zoom.x * factor)
	var after := camera.position + (screen_pos - half) / camera.zoom.x
	camera.position += before - after
	_clamp_camera()


func _set_zoom(z: float) -> void:
	z = clampf(z, MIN_ZOOM, MAX_ZOOM)
	camera.zoom = Vector2(z, z)
	layer.zoom = z
	party.zoom = z
	road_layer.zoom = z
	river_layer.zoom = z
	group_layer.zoom = z
	group_layer.queue_redraw()
	_clamp_camera()


func _clamp_camera() -> void:
	camera.position = camera.position.clamp(Vector2.ZERO, map_size)
	_update_view_rect()


func _update_view_rect() -> void:
	if road_layer == null:
		return
	var half := get_viewport_rect().size * 0.5 / camera.zoom.x
	road_layer.view_rect = Rect2(camera.position - half, half * 2.0)
	if road_layer.show_grid:
		road_layer.queue_redraw()


# --- Time ----------------------------------------------------------------------

func _set_speed(s: int) -> void:
	speed = s
	if s > 0:
		_last_speed = s
	for i in speed_buttons.size():
		speed_buttons[i].button_pressed = i == s


func _refresh_date() -> void:
	var day := int(hours / 24.0) + 1
	var h := int(hours) % 24
	var season: String = ["Spring", "Summer", "Autumn", "Winter"][int((day - 1) / 21) % 4]
	date_label.text = "%s, day %d   %02d:00" % [season, day, h]


# --- HUD -----------------------------------------------------------------------

func _build_hud() -> void:
	# a faint sepia wash over the map, under the HUD
	var wash := CanvasLayer.new()
	wash.layer = 1
	add_child(wash)
	var sepia := ColorRect.new()
	sepia.set_anchors_preset(Control.PRESET_FULL_RECT)
	sepia.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	sm.shader = load("res://src/campaign/sepia.gdshader")
	sepia.material = sm
	wash.add_child(sepia)

	hud = CanvasLayer.new()
	hud.layer = 2
	add_child(hud)

	var top := PanelContainer.new()
	top.add_theme_stylebox_override("panel", _box(PANEL, 0))
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	hud.add_child(top)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	top.add_child(row)
	date_label = _label("", TEXT, 17)
	date_label.custom_minimum_size.x = 210
	row.add_child(date_label)
	for i in SPEED_NAMES.size():
		var b := Button.new()
		b.text = SPEED_NAMES[i]
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_set_speed.bind(i))
		row.add_child(b)
		speed_buttons.append(b)
	status_label = _label("", MUTED, 14)
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(status_label)
	var cb := Button.new()
	cb.text = "Character"
	cb.focus_mode = Control.FOCUS_NONE
	cb.pressed.connect(_toggle_sheet)
	row.add_child(cb)
	market_button = Button.new()
	market_button.text = "Market"
	market_button.focus_mode = Control.FOCUS_NONE
	market_button.disabled = true
	market_button.pressed.connect(_open_market)
	row.add_child(market_button)
	tavern_button = Button.new()
	tavern_button.text = "Tavern"
	tavern_button.focus_mode = Control.FOCUS_NONE
	tavern_button.visible = false
	tavern_button.pressed.connect(func() -> void:
		_set_speed(0)
		tavern_panel.open(quests, here["id"]))
	row.add_child(tavern_button)
	var qb := Button.new()
	qb.text = "Quests"
	qb.focus_mode = Control.FOCUS_NONE
	qb.pressed.connect(func() -> void: tavern_panel.open(quests))
	row.add_child(qb)
	attack_button = Button.new()
	attack_button.text = "Attack the village"
	attack_button.focus_mode = Control.FOCUS_NONE
	attack_button.visible = false
	attack_button.pressed.connect(_attack_village)
	row.add_child(attack_button)
	var pb := Button.new()
	pb.text = "Party"
	pb.focus_mode = Control.FOCUS_NONE
	pb.pressed.connect(_toggle_party)
	row.add_child(pb)
	row.add_child(_label("Click: travel   Right-drag: pan   Wheel: zoom   Space: pause   F: find party   C: character   P: party   T: traffic   G: hexes", MUTED, 13))

	encounter = EncounterPanel.new()
	encounter.visible = false
	encounter.set_anchors_preset(Control.PRESET_CENTER)
	encounter.grow_horizontal = Control.GROW_DIRECTION_BOTH
	encounter.grow_vertical = Control.GROW_DIRECTION_BOTH
	encounter.attack.connect(_attack)
	encounter.leave.connect(func() -> void:
		encounter.visible = false
		_show_pending_event())
	encounter.spoils.connect(func(other: Group, loot: Dictionary) -> void:
		encounter.visible = false
		loot_panel.open(sim, player_group, other, loot))
	hud.add_child(encounter)

	battle_screen = BattleScreen.new()
	battle_screen.finished.connect(_battle_over)
	hud.add_child(battle_screen)
	battle_choice = BattleChoice.new()
	battle_choice.chosen.connect(_fight)
	hud.add_child(battle_choice)
	clash_panel = ClashPanel.new()
	clash_panel.fight.connect(_clash)
	clash_panel.withdraw.connect(func() -> void:
		rt_battle.withdraw()
		_rt_over())
	hud.add_child(clash_panel)
	tavern_panel = TavernPanel.new()
	tavern_panel.changed.connect(_on_player_changed)
	hud.add_child(tavern_panel)
	event_panel = EventPanel.new()
	event_panel.changed.connect(_on_player_changed)
	event_panel.fight.connect(_event_battle)
	hud.add_child(event_panel)
	loot_panel = LootPanel.new()
	loot_panel.changed.connect(_on_player_changed)
	loot_panel.closed.connect(_show_pending_event)
	hud.add_child(loot_panel)
	siege_panel = SiegePanel.new()
	siege_panel.assault.connect(_assault_siege)
	siege_panel.lift.connect(func(id: int) -> void:
		Sieges.end(sim, id)
		siege_panel.visible = false
		status_label.text = "You lift the siege of %s." % world.by_id[id]["name"]
		_set_here(here))
	hud.add_child(siege_panel)
	market_panel = MarketPanel.new()
	market_panel.changed.connect(_on_player_changed)
	hud.add_child(market_panel)

	party_panel = PartyPanel.new()
	party_panel.visible = false
	party_panel.changed.connect(_on_player_changed)
	party_panel.set_anchors_preset(Control.PRESET_CENTER)
	party_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	party_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	hud.add_child(party_panel)

	sheet = CharacterSheet.new()
	sheet.visible = false
	sheet.set_anchors_preset(Control.PRESET_CENTER)
	sheet.grow_horizontal = Control.GROW_DIRECTION_BOTH
	sheet.grow_vertical = Control.GROW_DIRECTION_BOTH
	sheet.changed.connect(_on_player_changed)
	hud.add_child(sheet)

	info_panel = PanelContainer.new()
	info_panel.add_theme_stylebox_override("panel", _box(PANEL, 8))
	info_panel.anchor_left = 1.0
	info_panel.anchor_right = 1.0
	info_panel.offset_left = -330
	info_panel.offset_right = -14
	info_panel.offset_top = 56
	info_panel.visible = false
	hud.add_child(info_panel)
	var iv := VBoxContainer.new()
	info_panel.add_child(iv)
	info_title = _label("", TEXT, 22)
	iv.add_child(info_title)
	info_body = RichTextLabel.new()
	info_body.bbcode_enabled = true
	info_body.fit_content = true
	info_body.scroll_active = false
	info_body.custom_minimum_size = Vector2(300, 0)
	info_body.add_theme_color_override("default_color", TEXT)
	info_body.add_theme_font_size_override("normal_font_size", 14)
	iv.add_child(info_body)

	var legend := PanelContainer.new()
	legend.add_theme_stylebox_override("panel", _box(PANEL, 8))
	legend.anchor_top = 1.0
	legend.anchor_bottom = 1.0
	legend.offset_left = 14
	legend.offset_bottom = -14
	legend.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hud.add_child(legend)
	hud.move_child(legend, 1) # under the screens that open over the map
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 3)
	legend.add_child(lv)
	lv.add_child(_label("Peoples", TEXT, 15))
	for id in world.factions:
		var f: Dictionary = world.factions[id]
		var h := HBoxContainer.new()
		var sw := ColorRect.new()
		sw.color = f["colour"]
		sw.custom_minimum_size = Vector2(14, 14)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(sw)
		h.add_child(_label(f["name"], TEXT, 13))
		lv.add_child(h)


func _show_info(s: Dictionary) -> void:
	if s.is_empty():
		info_panel.visible = false
		return
	info_panel.visible = true
	info_title.text = s["name"]
	var role: String = s["role"]
	var kind := role.capitalize()
	if s["source_kind"] == "camp":
		kind = "Great camp" if role == "town" else ("Camp" if role == "castle" else "Camp (village)")
	elif s["source_kind"] in ["port"]:
		kind = "Port town"
	elif s["source_kind"] in ["outpost"]:
		kind = "Walled outpost"
	elif s["source_kind"] == "mine":
		kind = "Mine"
	var col := world.faction_colour(s["faction"]).to_html(false)
	var lines := PackedStringArray()
	if s.get("ruin", false):
		info_title.text = "Ruins of %s" % s["name"]
		lines.append("[color=#a99a80]An abandoned village of the %s.[/color]" % _esc(world.faction_name(s["faction"])))
		info_body.text = "\n".join(lines)
		return
	lines.append("[color=#a99a80]%s[/color]" % kind)
	lines.append("[color=#%s]■[/color] %s  ·  clan %s (%s)" % [col, _esc(world.faction_name(s["faction"])), _esc(world.clan_name(s["clan"])), Gender.law_name(Gender.law_of(world, s["clan"]))])
	var lord := sim.character(int(s.get("lord", 0)))
	if lord != null:
		lines.append("Lord: %s" % _esc(_who(lord)))
	var sg := sim.settlement_group(s["id"])
	if sg != null and not sg.household.is_empty():
		lines.append("Living here: %s" % _esc(_names(sg.household, 8)))
	var mk := sim.market_of(s["id"])
	lines.append("Population %s" % _thousands(int(mk.people)))
	if s["defences"] != "" and s["defences"] != "none":
		lines.append("Defences: %s" % _esc(s["defences"]))
	var gar: Group = sim.garrisons.get(s["id"])
	if gar != null and gar.troop_count() - gar.levied > 0:
		var who := "Garrison"
		if gar.leader() != null:
			who += " under %s" % _esc(gar.leader().name)
		lines.append("%s: %d men — %s" % [who, gar.troop_count(), _esc(gar.describe_troops(sim.units, 3))])
	lines.append("Levy in war: about %s men" % _thousands(Population.levy_size(mk)))
	if s["note"] != "":
		lines.append("[color=#a99a80][i]%s[/i][/color]" % _esc(s["note"]))
	if role == "village":
		var c: Dictionary = world.by_id.get(s["bound_to"], {})
		if not c.is_empty():
			lines.append("Bound to %s" % _esc(c["name"]))
	else:
		var names := PackedStringArray()
		for vid in s["villages"]:
			names.append(_esc(world.by_id[vid]["name"]))
		lines.append("Villages: %s" % (", ".join(names) if not names.is_empty() else "none"))
	lines.append_array(_market_lines(sim.market_of(s["id"])))
	info_body.text = "\n".join(lines)


## Prices: what is cheap here, what is wanted, what the workshops make.
func _market_lines(m: Market) -> PackedStringArray:
	var db := sim.db
	var cheap := []
	var dear := []
	for g in db.count():
		var k := m.price(g) / db.base_price[g]
		if m.stock[g] >= 1.0 and k <= 0.85:
			cheap.append([k, g])
		if m.desired[g] > 0.01 and k >= 1.35:
			dear.append([-k, g])
	cheap.sort_custom(func(a, b): return a[0] < b[0])
	dear.sort_custom(func(a, b): return a[0] < b[0])
	var out := PackedStringArray()
	out.append("")
	out.append("[b]Market[/b]  ·  food needs met %d%%  ·  prosperity %d" % [int(m.food_filled * 100.0), int(m.prosperity)])
	if not cheap.is_empty():
		out.append("[color=#9fd08a]Cheap:[/color] " + _goods_list(m, cheap))
	if not dear.is_empty():
		out.append("[color=#f0a04b]Wanted:[/color] " + _goods_list(m, dear))
	if not m.workshops.is_empty():
		var made := PackedStringArray()
		for w in m.workshops:
			made.append(db.good_name(db.recipes[w["recipe"]]["output"]))
		out.append("Workshops make " + ", ".join(made))
	return out


func _goods_list(m: Market, list: Array) -> String:
	var parts := PackedStringArray()
	for i in mini(5, list.size()):
		var g: int = list[i][1]
		parts.append("%s %d" % [sim.db.good_name(g), int(round(m.price(g)))])
	return ", ".join(parts)


func _show_group(g: Group) -> void:
	info_panel.visible = true
	info_title.text = g.name
	var db := sim.db
	var lines := PackedStringArray()
	var col := world.faction_colour(g.faction).to_html(false)
	var owner := "Free traders" if g.clan == "" else "%s of %s" % ["Ship" if g.naval else "Caravan", _esc(world.clan_name(g.clan))]
	if not g.journey.is_empty():
		owner = "%d people on the move, %d armed men" % [g.people, g.troop_count()]
	if g.kind == "bandits":
		owner = "Outlaws, %d men" % g.troop_count()
	if g.kind == "lord":
		var held := PackedStringArray()
		for id in g.leader().holdings:
			held.append(world.by_id[id]["name"])
		owner = "Lord's army, %d men  ·  %s" % [g.troop_count(), _esc(", ".join(held)) if not held.is_empty() else "landless"]
	lines.append("[color=#%s]■[/color] %s  ·  %s%s" % [col, owner, _esc(world.faction_name(g.faction)), "" if g.landed else "  ·  landless"])
	var boss := g.leader()
	if WarbandAI.is_warband(g):
		if boss != null:
			lines.append("Led by %s" % _esc(_who(boss)))
		lines.append("Men: " + g.describe_troops(sim.units))
		if not g.household.is_empty():
			lines.append("With them: " + _esc(_names(g.household, 8)))
		lines.append({"war": "Marching to war", "hunt": "Hunting outlaws", "prey": "On the hunt", "home": "Going home", "roam": "Roaming"}.get(g.plan.get("do", ""), "Waiting"))
		info_body.text = "\n".join(lines)
		return
	if boss != null:
		lines.append("Led by %s, %d, level %d (trade %d, wayfinding %d)" % [_esc(boss.name), boss.age, boss.level, boss.skill("trade"), boss.skill("wayfinding")])
	lines.append(("Crew: " if g.naval else "Guards: ") + g.describe_troops(sim.units))
	lines.append("Travelling %s" % ["across country", "by road", "by water"][g.mode])
	lines.append("Silver %s  ·  wages %d a day" % [_thousands(int(g.gold)), int(g.wages(sim.units))])
	var cargo := PackedStringArray()
	for c in g.top_cargo(db, 5):
		cargo.append("%d %s" % [int(c[1]), db.good_name(c[0])])
	lines.append("Carrying: " + (", ".join(cargo) if not cargo.is_empty() else "nothing"))
	if g.target >= 0:
		lines.append("Heading to %s (%s)" % [_esc(sim.markets[g.target].settlement["name"]), g.plan.get("why", "")])
	lines.append("[color=#a99a80]%d trips, %s silver made trading[/color]" % [g.trips, _thousands(int(g.profit))])
	info_body.text = "\n".join(lines)


## "Aife (daughter of Brann), Nessa (slave), and 4 more".
func _names(people: Array[Hero], most: int) -> String:
	var out := PackedStringArray()
	for h in people.slice(0, most):
		out.append(_owned_name(h) if (h.owner != 0 or h.slave or h.father != 0) else h.name)
	if people.size() > most:
		out.append("and %d more" % (people.size() - most))
	return ", ".join(out)


## "Nessa (slave)", "Aife, daughter of Brann".
func _owned_name(o: Hero) -> String:
	if o.slave:
		return "%s (slave)" % o.name
	var dad := sim.character(o.father)
	if dad != null:
		return "%s (%s of %s)" % [o.name, "daughter" if o.female else "son", dad.name]
	return o.name


## "Brann (m), 41, married to Aife, 3 children" (or "you").
func _who(h: Hero) -> String:
	if h == player:
		return "you"
	var parts := PackedStringArray(["%s (%s), %d" % [h.name, "f" if h.female else "m", h.age]])
	var sp := sim.character(h.spouse)
	if sp != null:
		parts.append(("married to %s" if sp.alive else "widowed of %s") % sp.name)
	var ow := sim.character(h.owner)
	if ow != null:
		parts.append("owned by %s" % ow.name)
	if not h.rivals.is_empty():
		var rv := PackedStringArray()
		for id in h.rivals:
			rv.append(sim.character(id).name)
		parts.append("at war with " + ", ".join(rv))
	var own := PackedStringArray()
	for id in h.owned:
		var o := sim.character(id)
		if o != null and o.alive:
			own.append(_owned_name(o))
	if not own.is_empty():
		parts.append("owns " + ", ".join(own))
	var kids := 0
	for id in h.children:
		var c := sim.character(id)
		if c != null and c.alive:
			kids += 1
	if kids > 0:
		parts.append("%d child%s" % [kids, "" if kids == 1 else "ren"])
	return ", ".join(parts)


# --- helpers -----------------------------------------------------------------

static func _esc(t: String) -> String:
	return t.replace("[", "[lb]")


static func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out


## Keeps after the group we chase; when we reach it, we meet.
func _follow(dh: float) -> void:
	if pursuit == null:
		return
	if not sim.groups.has(pursuit):
		pursuit = null
		return
	var meet := MEET_HEXES * world.hex.squash * world.hex.unit
	if party.position.distance_to(pursuit.pos) <= meet:
		var met := pursuit
		pursuit = null
		party.go_to(party.position)
		_set_speed(0)
		encounter.meet(player_group, met, sim.units)
		return
	_pursuit_hours += dh
	if _pursuit_hours >= 1.0 or not party.is_moving():
		_pursuit_hours = 0.0
		party.go_to(pursuit.pos)


## The player assaults the settlement he besieges.
func _assault_siege(id: int) -> void:
	siege_panel.visible = false
	var g: Group = sim.garrisons.get(id)
	if g == null or g.fit_count() == 0:
		Sieges.yield_to(sim, id)
		loot_panel.open(sim, player_group, g, sim.loot_of(g, true))
		return
	_siege_assault = id
	_attack(g)


## What the siege battle needs to know: the settlement, its defences and the works built.
func _siege_spec(id: int) -> Dictionary:
	var m := sim.market_of(id)
	var s := Sieges.of(sim, id)
	return {"id": id, "kind": String(m.settlement.get("defences", "none")), "people": m.people, "culture": m.culture,
		"ladders": int(s.get("ladders", 0.0)), "ram": float(s.get("ram", 0.0)) >= 1.0, "seed": id}


## What the world's sieges did this hour that concerns the player: a settlement starved into
## yielding to him; a lord come to relieve the place he besieges.
func _siege_news() -> void:
	while not sim.yielded_to_player.is_empty():
		var id: int = sim.yielded_to_player.pop_front()
		var g: Group = sim.garrisons.get(id)
		Sieges.yield_to(sim, id)
		_set_speed(0)
		status_label.text = "%s, starving, opens its gates to you." % world.by_id[id]["name"]
		journal.append("%s: %s" % [_date(), status_label.text])
		siege_panel.visible = false
		if g != null:
			loot_panel.open(sim, player_group, g, sim.loot_of(g, true))
		_set_here(here)
	if sim.player_attacked_by != 0:
		var lord := sim.group_by_id(sim.player_attacked_by)
		sim.player_attacked_by = 0
		if lord != null and sim.groups.has(lord):
			_set_speed(0)
			var sg := Sieges.by(sim, player_group)
			var what := "to break your siege of %s" % world.by_id[sg[0]]["name"] if not sg.is_empty() else "for you"
			encounter.relief(player_group, lord, sim.units, what, func() -> void:
				if not sg.is_empty():
					Sieges.end(sim, sg[0])
				encounter.visible = false
				status_label.text = "You give way to %s." % lord.name
				_set_here(here))


## The player attacks: he chooses to fight it himself (RTView) or to command from the rear
## (the round-by-round battle screen, TacticalBattle).
func _attack(other: Group) -> void:
	encounter.visible = false
	_foe = other
	player_group.pos = party.position
	_set_speed(0)
	battle_choice.ask(player_group, other)


func _fight(real_time: bool) -> void:
	battle_choice.visible = false
	if real_time:
		rt_battle = RTBattle.new()
		rt_battle.setup(player_group, _foe, sim.units, world, sim.rng, player)
		if _siege_assault >= 0:
			rt_battle.siege = _siege_spec(_siege_assault)
		clash_panel.ask(rt_battle)
		return
	var tb := TacticalBattle.new()
	tb.setup(player_group, _foe, sim.units, world, sim.rng)
	if _siege_assault >= 0:
		# fought from the rear: the defences count as a lasting edge for the defenders
		tb.mods.append({"side": 1, "what": "all", "mult": Sieges.hold(sim, _siege_assault, player_group), "rounds": 9999})
	tb.start()
	battle_screen.open(tb)


## A clash of the real-time battle, with the men the player picked.
func _clash(picks: Dictionary) -> void:
	var rt := rt_battle.clash(picks)
	rt_view = RTView.new()
	hud.add_child(rt_view)
	rt_view.start(rt, world.faction_colour(START_FACTION), world.faction_colour(_foe.faction) if _foe.faction != START_FACTION else Color(0.75, 0.25, 0.2))
	rt_view.finished.connect(func(_rep: Dictionary) -> void:
		rt_view.queue_free()
		rt_view = null
		rt_battle.clash_over()
		if rt_battle.state == "between":
			clash_panel.ask(rt_battle)
		else:
			_rt_over())


func _rt_over() -> void:
	var rep := rt_battle.report
	rt_battle = null
	_battle_over(rep)


func _battle_over(rep: Dictionary) -> void:
	sim.finish_battle(player_group, _foe, rep, true)
	quests.battle(_foe, rep)
	if _siege_assault >= 0:
		if rep["winner"] == 0:
			Sieges.end(sim, _siege_assault) # taken: the spoils screen opens it
		else:
			var s := Sieges.of(sim, _siege_assault)
			if not s.is_empty(): # thrown back: the works are spent
				s["ladders"] = 0.0
				s["ram"] = 0.0
		_siege_assault = -1
		_set_here(here)
	encounter.report(rep, player_group, _foe)
	_update_context()
	var next := {}
	if not _event_fight.is_empty():
		var key := "on_win" if rep["winner"] == 0 else ("on_loss" if rep["winner"] == 1 else "")
		if key != "" and _event_fight.has(key):
			next = events.by_id(_event_fight[key])
		_event_fight = {}
	if next.is_empty():
		next = events.draw("won" if rep["winner"] == 0 else "lost", 0.5) if rep["winner"] >= 0 else {}
	_pending_event = next
	group_layer.queue_redraw()
	_on_player_changed()
	if party_panel.visible:
		party_panel.refresh()


## Midnight for the player's band: wages are paid and the wounded rest.
func _player_day() -> void:
	player_group.gold += Lords.income(sim, player) # the player's own settlements, if any
	player_group.gold -= player_group.wages(sim.units)
	sim.heal_day(player_group)
	layer.queue_redraw() # villages ruined or founded overnight
	var news := Upkeep.day(player_group, sim.db, sim.units, sim.rng)
	for line in news:
		journal.append("%s: %s" % [_date(), line])
	if journal.size() > 30:
		journal = journal.slice(journal.size() - 30)
	if not news.is_empty():
		status_label.text = news[news.size() - 1]
	_on_player_changed()
	if party_panel.visible:
		party_panel.refresh()
	_update_context()
	_offer_event(events.draw("day", DAY_EVENT_CHANCE))


## Where the band is, for the events: in a settlement or in the wild, and among which people.
func _update_context() -> void:
	var near: Market = null
	for m in sim.markets:
		if near == null or m.pos.distance_squared_to(party.position) < near.pos.distance_squared_to(party.position):
			near = m
	events.context = {"role": "" if here.get("ruin", false) else here.get("role", ""), "culture": near.culture if near != null else "torc",
		"clan": near.settlement.get("clan", "") if near != null else "",
		"settlement": here.get("name", "")}
	player_group.pos = party.position


func _offer_event(e: Dictionary) -> void:
	if e.is_empty():
		return
	if event_panel.visible or battle_screen.visible or encounter.visible or loot_panel.visible or rt_view != null or battle_choice.visible:
		_pending_event = e
		return
	_set_speed(0)
	event_panel.open(e, events)


func _show_pending_event() -> void:
	if not _pending_event.is_empty():
		var e := _pending_event
		_pending_event = {}
		_offer_event(e)


## An event led to a fight: an enemy band raised on the spot, fought on the battle screen.
func _event_battle(spec: Dictionary) -> void:
	_event_fight = spec
	_attack(events.make_enemy(spec))


func _date() -> String:
	return "day %d" % (int(hours / 24.0) + 1)


func _toggle_party() -> void:
	party_panel.visible = not party_panel.visible
	sheet.visible = false
	if party_panel.visible:
		party_panel.show_group(player_group, sim.units, sim.db, journal)


func _toggle_sheet() -> void:
	party_panel.visible = false
	sheet.visible = not sheet.visible
	if sheet.visible:
		sheet.show_hero(player, true, player_group, sim)


## The player's skills that show on the map: wayfinding speeds the march.
func _on_player_changed() -> void:
	player_group.apply_skills(PartyToken.BASE_UNITS_PER_DAY, Group.DEFAULT_CAPACITY, sim.units)
	party.speed_factor = player_group.speed / PartyToken.BASE_UNITS_PER_DAY * Upkeep.speed_factor(player_group)
	party.display_name = "%s's warband" % player.name


func _box(c: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(10)
	return sb


func _label(text: String, color: Color, size_px: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size_px)
	return l


func _run_cli() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			args[kv[0]] = kv[1] if kv.size() > 1 else ""
	if args.has("at"):
		var s: Dictionary = world.by_id.get(int(args["at"]), {})
		if not s.is_empty():
			party.position = s["pos"] + Vector2(14, 10)
			camera.position = party.position
	if args.has("zoom"):
		_set_zoom(float(args["zoom"]))
	if args.has("goto"):
		var t: Dictionary = world.by_id.get(int(args["goto"]), {})
		if not t.is_empty():
			party.go_to(t["pos"], t)
			layer.set_selected(t)
			_show_info(t)
	if args.has("days"):
		sim.advance(float(args["days"]) * 24.0)
		hours += float(args["days"]) * 24.0
		group_layer.queue_redraw()
		_refresh_date()
	if args.has("traffic"):
		road_layer.show_traffic = true
	if args.has("grid"):
		road_layer.show_grid = true
		_update_view_rect()
	if args.has("show"):
		var best: Group = null
		for g in sim.groups:
			if g.target >= 0 and (best == null or g.pos.distance_to(camera.position) < best.pos.distance_to(camera.position)):
				best = g
		if args["show"] == "caravan" and best != null:
			group_layer.hovered = best
			_show_group(best)
		elif args["show"].is_valid_int():
			var st: Dictionary = world.by_id.get(int(args["show"]), {})
			if not st.is_empty():
				layer.set_hovered(st)
				_show_info(st)
	if args.has("hours"):
		party.advance(float(args["hours"]))
		hours += float(args["hours"])
		_refresh_date()
	if args.has("xp"):
		player.add_xp(int(args["xp"]))
	if args.has("sheet"):
		_toggle_sheet()
	if args.has("days"):
		for d in int(args["days"]):
			_player_day()
	if args.has("spares"):
		player_group.add_item(UnitDB.item_key("polearm", "spear", 3, 2), 2)
		player_group.add_item(UnitDB.item_key("heavy", "armour", 2, 1), 3)
		player_group.add_item(UnitDB.horse(1), 1)
		player_group.add_item(UnitDB.horse(3), 1)
		player_group.add_item(sim.units.shield(), 2)
		player_group.prisoners = {"irami/spearman/shield/trained": 4, "irami/archer/noshield/novice": 2}
	if args.has("meet") or args.has("fight"):
		var near: Group = null
		for g in sim.groups:
			if not g.naval and (near == null or g.pos.distance_to(party.position) < near.pos.distance_to(party.position)):
				near = g
		if near != null:
			party.position = near.pos
			camera.position = near.pos
			encounter.meet(player_group, near, sim.units)
			if args.has("fight"):
				if args.has("strong"):
					sim.units.raise_into(player_group, sim.rng, START_FACTION, "warband", int(args["strong"]))
				_attack(near)
				if args.has("rt"): # the real-time battle's first clash, run --rt=SECONDS with the hero fighting on his own
					_fight(true)
					if args.has("field"): # --field=KIND [--rough]: that kind of ground
						rt_battle.field_kind = args["field"]
						rt_battle.field_rough = args.has("rough")
					if not args.has("pick"): # --pick: leave the screen where the men are picked
						clash_panel.visible = false
						_clash({})
						if not args.has("deploy"): # --deploy: show the deployment instead
							rt_view.paused = false
							rt_view.deploying = false
						rt_view.sim.hero_ai = true
						for i in int(float(args["rt"]) * 30.0):
							rt_view.sim.step(1.0 / 30.0)
						rt_view.sim.hero_ai = false
						if args.has("combat"): # --combat: the combat view, on the hero
							rt_view.set_mode("combat")
							rt_view.paused = true
				else:
					_fight(false)
				for i in (0 if args.has("rt") else int(args.get("rounds", "0"))):
					var tb := battle_screen.battle
					if tb.state == "event":
						var cs := tb.choices()
						for j in cs.size():
							if cs[j]["ok"]:
								tb.choose(j)
								break
					elif tb.state == "orders":
						tb.give_order("advance")
				if not args.has("rt"):
					battle_screen.refresh()
	if args.has("market"):
		_set_here(world.by_id[int(args["market"])])
		_open_market()
	if args.has("besiege"): # --besiege=SETTLEMENT_ID [--days=N]: lay siege there, N days on
		var bs: Dictionary = world.by_id[int(args["besiege"])]
		party.position = bs["pos"]
		party.go_to(party.position)
		player_group.pos = party.position
		_set_here(bs)
		_attack_village()
		sim.advance(24.0 * float(args.get("days", "0")))
		siege_panel.refresh()
	if args.has("tavern"):
		_set_here(world.by_id[int(args["tavern"])])
		tavern_panel.open(quests, int(args["tavern"]))
	if args.has("event"):
		_update_context()
		event_panel.open(events.by_id(args["event"]), events)
	if args.has("party"):
		_toggle_party()
	if args.has("screenshot"):
		while rt_view != null and not rt_view._baked:
			await get_tree().process_frame
		for i in 4:
			await get_tree().process_frame
		while rt_view != null and rt_view._close_busy:
			await get_tree().process_frame
		for i in 4:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(args["screenshot"])
		get_tree().quit()

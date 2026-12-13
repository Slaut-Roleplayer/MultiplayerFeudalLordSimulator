class_name MenSprites
extends RefCounted
## The battle's men and horses as seen from straight above (sheets baked by tools/sprite_bake
## into assets/battle/men, laid out by men.json): which sheet a man wears, which row and frame
## he is in, drawn turned to his facing, his shield in his side's colour.

const DIR := "res://assets/battle/men/"

var meta: Dictionary
var view_rot := 0.0 # the view's turn (the combat view turns with the hero)
var rules: Dictionary # realtime.json view.sprites
var _sheets := {} # name -> Texture2D
var _teams := {} # name -> Texture2D (the shield, white: tinted with the side's colour)
var _row := {} # row name -> index
var _horse_row := {}


func _init(p_rules: Dictionary) -> void:
	rules = p_rules
	meta = JSON.parse_string(FileAccess.get_file_as_string(DIR + "men.json"))
	for i in meta["rows"].size():
		_row[meta["rows"][i]] = i
	for i in meta["horse"]["rows"].size():
		_horse_row[meta["horse"]["rows"][i]] = i
	for n: String in meta["sheets"]:
		_sheets[n] = load(DIR + n + ".png")
		if n.ends_with("_shield"):
			_teams[n] = load(DIR + n + "_team.png")
	for n: String in meta["horse"]["sheets"]:
		_sheets[n] = load(DIR + n + ".png")


## His sheet: body (woman or man; no armour: a peasant's clothes, armour: a ranger's), his
## weapon, his shield.
func sheet_of(m: RTSoldier) -> String:
	var body := "%s_%s" % ["f" if m.female else "m", "light" if m.armour == "" else "medium"]
	var arms: String = {"melee": "sword", "polearm": "spear", "ranged": "bow", "unarmed": "unarmed"}.get(m.weapon, "sword")
	if m.shield and arms in ["sword", "spear"]:
		arms += "_shield"
	return body + "_" + arms


## What he is doing now, as [row, frame].
func pose_of(m: RTSoldier, now: float) -> Array:
	var seed := float(m.get_instance_id() % 997) * 0.37 # each man his own step
	var sec: Dictionary = meta["seconds"]
	var v := m.vel.length()
	if now - m.hit_at < float(sec["hit"]):
		return ["hit", _once(now - m.hit_at, float(sec["hit"]))]
	if m.stun > 0.0:
		return ["hit", 4]
	if now - m.struck_at < float(rules["strike"]):
		return ["strike", _once(now - m.struck_at, float(rules["strike"]))]
	if now - m.shot_at < float(rules["shoot"]):
		return ["shoot", 0]
	if now - m.blocked_at < float(rules["block"]):
		return ["block", _once(now - m.blocked_at, float(rules["block"]))]
	if m.mounted:
		return ["ride", _loop(now + seed, float(sec["ride"]))]
	if v > float(rules["run_from"]):
		return ["run", _loop(now * v / float(rules["run_speed"]) + seed, float(sec["run"]))]
	if v > float(rules["walk_from"]):
		return ["walk", _loop(now * v / float(rules["walk_speed"]) + seed, float(sec["walk"]))]
	return ["idle", _loop(now + seed, float(sec["idle"]))]


## His horse's row and frame.
func horse_pose(m: RTSoldier, now: float) -> Array:
	var seed := float(m.get_instance_id() % 991) * 0.41
	var v := m.vel.length()
	if v > float(rules["gallop_from"]):
		return ["run", _loop(now * v / float(rules["gallop_speed"]) + seed, 0.6)]
	if v > float(rules["walk_from"]):
		return ["walk", _loop(now * v / float(rules["horse_walk_speed"]) + seed, 1.0)]
	return ["idle", _loop(now + seed, 2.0)]


func horse_of(m: RTSoldier) -> String:
	var hs: Array = meta["horse"]["sheets"]
	return hs[m.get_instance_id() % hs.size()]


func _loop(t: float, length: float) -> int:
	var n := int(meta["frames"])
	return int(fposmod(t / length, 1.0) * n) % n


func _once(t: float, length: float) -> int:
	var n := int(meta["frames"])
	return clampi(int(t / length * n), 0, n - 1)


## Draw him at p (screen), zoom pixels a metre, facing his way. pose: [row, frame].
func draw_man(c: CanvasItem, m: RTSoldier, p: Vector2, zoom: float, pose: Array, colour: Color, tint := Color.WHITE) -> void:
	var n := sheet_of(m)
	var px := float(meta["frame_px"])
	var src := Rect2(int(pose[1]) * px, int(_row[pose[0]]) * px, px, px)
	var side := float(meta["frame_m"]) * zoom
	# the sheets face down; a rider sits his horse the way it points
	c.draw_set_transform(p, (m.heading if m.mounted else m.facing).angle() - PI * 0.5 + view_rot)
	var dst := Rect2(-Vector2.ONE * side * 0.5, Vector2.ONE * side)
	c.draw_texture_rect_region(_sheets[n], dst, src, tint)
	if _teams.has(n):
		c.draw_texture_rect_region(_teams[n], dst, src, Color(colour, float(rules["team_alpha"])))
	c.draw_set_transform(Vector2.ZERO)


func draw_horse(c: CanvasItem, m: RTSoldier, p: Vector2, zoom: float, pose: Array, tint := Color.WHITE, facing := Vector2.ZERO) -> void:
	if facing == Vector2.ZERO:
		facing = m.heading
	var hm: Dictionary = meta["horse"]
	var px := float(hm["frame_px"])
	var src := Rect2(int(pose[1]) * px, int(_horse_row[pose[0]]) * px, px, px)
	var side := float(hm["frame_m"]) * zoom
	c.draw_set_transform(p, facing.angle() - PI * 0.5 + view_rot)
	c.draw_texture_rect_region(_sheets[horse_of(m)], Rect2(-Vector2.ONE * side * 0.5, Vector2.ONE * side), src, tint)
	c.draw_set_transform(Vector2.ZERO)

class_name RTSim
extends RefCounted
## A real-time battle, seen from above (rules in data/battle/realtime.json; the view is RTView).
##
## Side 0 is the player's band, side 1 the enemy. Men are circles with a sword (melee), a
## spear (polearm) or a bow (ranged), sorted into groups by class (infantry, cavalry,
## missile, missile cavalry). Each group follows an order (move, follow, hold, charge), a
## formation (line, loose, shield wall, square, wedge) and fire control (fire at will or
## hold fire, skirmish). The player's hero moves and strikes as the player says (hero_move,
## hero_aim, hero_attack); with hero_ai he fights on his own (tests). At most max_on_field
## men are on the field; the rest come in waves from their side's edge. Each fallen man is
## taken from his group at once (dead, or wounded); a side whose spirits break runs. The
## report has the same shape as TacticalBattle's, for WorldSim.finish_battle.

const GROUPS := ["infantry", "cavalry", "missile", "missile_cavalry"]
const PATH := "res://data/battle/realtime.json"

static var _rules := {}

var r := {}
var units: UnitDB
var rng: RandomNumberGenerator
var groups: Array[Group] = [] # [player's band, enemy]
var terrain := {}
var field := Vector2(1800, 1100)
var soldiers: Array[RTSoldier] = []
var arrows: Array[Dictionary] = [] # {pos, vel, side, dmg, left}
var reserve := [{}, {}] # unit key -> men not yet on the field
var cap := [0, 0]
var orders := [{}, {}] # side -> group -> {order, formation, fire, skirmish, anchor, facing}
var morale := [70.0, 70.0]
var start_men := [0, 0]
var lost := [0, 0]
var hurt := [0, 0]
var time := 0.0
var state := "fighting" # fighting, done
var report := {}
var log: Array[String] = []

var hero: RTSoldier
var hero_ai := false
var hero_move := Vector2.ZERO
var hero_aim := Vector2.ZERO
var hero_attack := false

var _gear_next := {} # "side|key" -> how many of that stack have taken their gear
var _wound_p := [0.4, 0.4]
var _hash := {}
var _flee_tick := 0.0


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _rules


func setup(me: Group, foe: Group, p_units: UnitDB, world: WorldData, p_rng: RandomNumberGenerator, player: Hero = null) -> void:
	r = rules()
	units = p_units
	rng = p_rng
	groups = [me, foe]
	field = Vector2(float(r["field"][0]), float(r["field"][1]))
	terrain = Battle.terrain_at(world, (me.pos + foe.pos) * 0.5) if world != null else {"name": "open ground", "ranged": 1.0, "mounted": 1.0}
	var total := 0
	for s in 2:
		var g: Group = groups[s]
		for k in g.troops:
			if g.fit(k) > 0:
				reserve[s][k] = g.fit(k)
		start_men[s] = g.fit_count()
		total += start_men[s]
		_wound_p[s] = Battle.wound_share(g)
		morale[s] = float(r["morale"]["start"]) * Battle.start_morale(g, units)
		for gr in GROUPS:
			orders[s][gr] = {"order": "hold", "formation": "line", "fire": true, "skirmish": false,
				"anchor": _home(s, gr), "facing": Vector2.RIGHT if s == 0 else Vector2.LEFT}
	var most := int(r["max_on_field"])
	for s in 2:
		cap[s] = maxi(mini(start_men[s], 10), int(most * float(start_men[s]) / maxf(1.0, total)))
	if player != null:
		hero = _make_hero(player)
		soldiers.append(hero)
		# when the hero fights on his own (hero_ai), he charges
		orders[0]["hero"] = {"order": "charge", "formation": "loose", "fire": true, "skirmish": false, "anchor": hero.pos, "facing": Vector2.RIGHT}
	for s in 2:
		_wave(s)
	log.append("The battle is joined on %s." % terrain.get("name", "open ground"))


## Where a group stands at the start: infantry in the middle, archers before them, riders
## on the wings.
func _home(s: int, gr: String) -> Vector2:
	var x := 220.0 if s == 0 else field.x - 220.0
	var ahead := 70.0 if s == 0 else -70.0
	match gr:
		"missile":
			return Vector2(x + ahead, field.y * 0.5)
		"cavalry":
			return Vector2(x - ahead * 0.5, field.y * 0.22)
		"missile_cavalry":
			return Vector2(x - ahead * 0.5, field.y * 0.78)
	return Vector2(x, field.y * 0.5)


static func class_of(units: UnitDB, key: String) -> String:
	var u := units.unit(key)
	var archer: bool = u["type"] == "archer"
	if u["mounted"]:
		return "missile_cavalry" if archer else "cavalry"
	return "missile" if archer else "infantry"


# --- men onto the field ------------------------------------------------------------

## Men from the side's reserve onto the field, up to its share, at its edge.
func _wave(s: int) -> void:
	var room: int = int(cap[s]) - _active_count(s)
	if room <= 0:
		return
	var keys: Array = reserve[s].keys()
	var left := 0
	for k in keys:
		left += int(reserve[s][k])
	if left == 0:
		return
	var take := mini(room, left)
	var n := 0
	while n < take:
		var any := false
		for k in keys:
			if n >= take:
				break
			if int(reserve[s][k]) <= 0:
				continue
			# by share of the reserve, at least one of each stack in turn
			reserve[s][k] = int(reserve[s][k]) - 1
			soldiers.append(_make(s, k))
			n += 1
			any = true
		if not any:
			break
	if time > 0.0:
		log.append("%s: %d more men come onto the field." % [_side_name(s), n])


func _make(s: int, k: String) -> RTSoldier:
	var g: Group = groups[s]
	var u := units.unit(k)
	var m := RTSoldier.new()
	m.side = s
	m.key = k
	m.group = class_of(units, k)
	m.mounted = u["mounted"]
	m.female = u.get("female", false)
	m.shield = u["shield"]
	m.weapon = units.weapon_kind(k)
	var t: Dictionary = units.rules["types"][u["type"]]
	var rank := float(units.rules["ranks"][u["rank"]]["power"])
	var gear := _gear_for(s, g, k)
	m.atk = (float(units.rules["base"]["atk"]) + float(t["atk"]) + units.item_power(gear[0])) * rank
	m.def = float(units.rules["base"]["def"]) + float(t["def"]) + units.item_power(gear[1])
	if m.shield:
		m.def += units.item_power(units.shield()) * 0.6
	m.hp = float(units.hp(k))
	m.max_hp = m.hp
	if m.weapon == "ranged":
		m.ammo = int(r["weapons"]["ranged"]["ammo"])
	var home: Vector2 = orders[s][m.group]["anchor"]
	var edge := 40.0 if s == 0 else field.x - 40.0
	m.pos = Vector2(edge if time > 0.0 else home.x, home.y) + Vector2(rng.randf_range(-30, 30), rng.randf_range(-60, 60))
	m.facing = Vector2.RIGHT if s == 0 else Vector2.LEFT
	m.think_in = rng.randf() * 0.4
	return m


## The n-th man of a stack takes the n-th best weapon and armour it holds.
func _gear_for(s: int, g: Group, k: String) -> Array:
	var use := g.stack_use(units, k)
	var idx := int(_gear_next.get("%d|%s" % [s, k], 0))
	_gear_next["%d|%s" % [s, k]] = idx + 1
	return [_nth(use["weapon"], idx), _nth(use["armour"], idx)]


func _nth(have: Dictionary, i: int) -> String:
	var ids := have.keys()
	ids.sort_custom(func(a: String, b: String) -> bool: return units.item_power(a) > units.item_power(b))
	for id in ids:
		if i < int(have[id]):
			return id
		i -= int(have[id])
	return ""


func _make_hero(h: Hero) -> RTSoldier:
	var hr: Dictionary = r["hero"]
	var m := RTSoldier.new()
	m.side = 0
	m.hero = h
	m.group = "hero"
	var w: String = h.equipment.get("weapon", "")
	m.weapon = units.item_kind(w) if w != "" else "melee"
	if not m.weapon in ["melee", "polearm", "ranged"]:
		m.weapon = "melee"
	m.atk = float(hr["atk"]) + units.item_power(w) + float(hr["per_strength"]) * h.attribute("strength")
	m.def = float(hr["def"]) + units.item_power(h.equipment.get("armour", "")) + float(hr["per_agility"]) * h.attribute("agility")
	m.mounted = h.equipment.get("mount", "") != ""
	m.hp = float(hr["hp"])
	m.max_hp = m.hp
	m.ammo = int(r["weapons"]["ranged"]["ammo"]) if m.weapon == "ranged" else 0
	m.pos = Vector2(170.0, field.y * 0.5)
	return m


func _side_name(s: int) -> String:
	return groups[s].name if s < groups.size() and groups[s].name != "" else ("Your men" if s == 0 else "The enemy")


# --- orders ------------------------------------------------------------------------

## Gives an order to groups of a side: "move" (to `at`), "follow", "hold", "charge".
func order(s: int, which: Array, what: String, at := Vector2.ZERO) -> void:
	for gr in which:
		var o: Dictionary = orders[s][gr]
		o["order"] = what
		match what:
			"move":
				o["anchor"] = at
				o["facing"] = (_enemy_centre(s) - at).normalized() if _enemy_centre(s) != at else o["facing"]
			"hold":
				o["anchor"] = _centre(s, gr, o["anchor"])


func formation(s: int, which: Array, f: String) -> void:
	for gr in which:
		orders[s][gr]["formation"] = f


func toggle_fire(s: int, which: Array) -> void:
	for gr in which:
		orders[s][gr]["fire"] = not orders[s][gr]["fire"]


func toggle_skirmish(s: int, which: Array) -> void:
	for gr in which:
		orders[s][gr]["skirmish"] = not orders[s][gr]["skirmish"]


func _centre(s: int, gr: String, fallback: Vector2) -> Vector2:
	var c := Vector2.ZERO
	var n := 0
	for m in soldiers:
		if m.side == s and m.group == gr and m.active():
			c += m.pos
			n += 1
	return c / n if n > 0 else fallback


func _enemy_centre(s: int) -> Vector2:
	var c := Vector2.ZERO
	var n := 0
	for m in soldiers:
		if m.side != s and m.active():
			c += m.pos
			n += 1
	return c / n if n > 0 else Vector2(field.x - 200.0 if s == 0 else 200.0, field.y * 0.5)


## The enemy's commander: archers shoot from where they stand, the rest charge after a while.
func _enemy_orders() -> void:
	if time >= float(r["enemy_charge_after"]) and orders[1]["infantry"]["order"] == "hold":
		order(1, ["infantry", "cavalry"], "charge")
		order(1, ["missile_cavalry"], "charge")


# --- the step ----------------------------------------------------------------------

func step(dt: float) -> void:
	if state == "done":
		return
	time += dt
	_enemy_orders()
	if hero_ai:
		_auto_orders()
	_rehash()
	_slots()
	for m in soldiers:
		if m.gone:
			continue
		m.cooldown = maxf(0.0, m.cooldown - dt)
		if m == hero and not hero_ai:
			_hero_step(m, dt)
		elif m.fleeing:
			_flee_step(m, dt)
		else:
			_soldier_step(m, dt)
	_separate()
	_arrows_step(dt)
	_morale_step(dt)
	for s in 2:
		if _active_count(s) < cap[s] * float(r["wave_at"]) and morale[s] >= float(r["morale"]["rout_at"]):
			_wave(s)
	_check_end()


## With hero_ai (tests), the player's side fights like the enemy.
func _auto_orders() -> void:
	if time >= float(r["enemy_charge_after"]) and orders[0]["infantry"]["order"] == "hold":
		order(0, ["infantry", "cavalry", "missile_cavalry"], "charge")


func _active_count(s: int) -> int:
	var n := 0
	for m in soldiers:
		if m.side == s and m.active() and m != hero:
			n += 1
	return n


# --- formations --------------------------------------------------------------------

## Every 0.3 s, each group's men get their places in its formation, around its anchor.
var _slot_tick := 0.0


func _slots() -> void:
	_slot_tick -= 1.0
	if _slot_tick > 0.0:
		return
	_slot_tick = 9.0
	for s in 2:
		for gr in GROUPS:
			var o: Dictionary = orders[s][gr]
			var men: Array[RTSoldier] = []
			for m in soldiers:
				if m.side == s and m.group == gr and m.active():
					men.append(m)
			if men.is_empty():
				continue
			var anchor: Vector2 = o["anchor"]
			if o["order"] == "follow" and hero != null and hero.active() and s == 0:
				anchor = hero.pos - hero.facing * 50.0
			var f: Vector2 = o["facing"]
			var places := shape(o["formation"], men.size(), anchor, f)
			for i in men.size():
				men[i].slot = places[i]


## Places for n men in a formation around `anchor`, facing `f`.
func shape(form: String, n: int, anchor: Vector2, f: Vector2) -> Array[Vector2]:
	var fr: Dictionary = r["formations"][form]
	var sp := float(fr["spacing"])
	var right := Vector2(-f.y, f.x)
	var out: Array[Vector2] = []
	match form:
		"square":
			var per := maxi(1, ceili(n / 4.0))
			var half := per * sp * 0.5
			for i in n:
				var side := i / per
				var t := (i % per) * sp - half
				var p := Vector2.ZERO
				match side:
					0: p = f * half + right * t
					1: p = right * half - f * t
					2: p = -f * half - right * t
					_: p = -right * half + f * t
				out.append(anchor + p)
		"wedge":
			var row := 0
			var i := 0
			while i < n:
				for c in row + 1:
					if i >= n:
						break
					out.append(anchor + f * (-row * sp) + right * ((c - row * 0.5) * sp))
					i += 1
				row += 1
		_:
			var w := mini(int(fr["width"]), n)
			for i in n:
				var col := i % w
				var row := i / w
				out.append(anchor + right * ((col - (w - 1) * 0.5) * sp) - f * (row * sp))
	return out


# --- a man's second ----------------------------------------------------------------

func _soldier_step(m: RTSoldier, dt: float) -> void:
	var o: Dictionary = orders[m.side][m.group]
	m.think_in -= dt
	if m.think_in <= 0.0 or m.target == null or not m.target.active():
		m.think_in = 0.4
		m.target = _nearest_enemy(m)
	var t := m.target
	var wr: Dictionary = r["weapons"][m.weapon]
	var dist := m.pos.distance_to(t.pos) if t != null else INF
	var reach := float(wr["reach"]) + 2.0 * float(r["radius"])
	var shooter := m.weapon == "ranged" and m.ammo > 0
	var want := m.slot
	if t != null and shooter and o["fire"] and dist <= float(wr["range"]) * float(terrain.get("ranged", 1.0)):
		# skirmishers keep their distance; others shoot from where they are
		if o["skirmish"] and dist < float(wr["range"]) * float(r["skirmish_keep"]):
			want = m.pos + (m.pos - t.pos).normalized() * 60.0
		elif o["order"] == "charge":
			want = m.pos
		_shoot(m, t)
	elif t != null and (o["order"] == "charge" or dist <= reach + 25.0 or (shooter == false and m.weapon == "ranged" and dist < 120.0)):
		want = t.pos
		if dist <= reach:
			want = m.pos
			_strike(m, t)
	_move_toward(m, want, dt)
	if t != null and dist < 200.0:
		m.facing = (t.pos - m.pos).normalized()
	elif m.vel.length() > 5.0:
		m.facing = m.vel.normalized()


func _hero_step(m: RTSoldier, dt: float) -> void:
	var sp := float(r["speed"]["mounted" if m.mounted else "hero"])
	m.vel = hero_move.normalized() * sp if hero_move != Vector2.ZERO else Vector2.ZERO
	m.pos = (m.pos + m.vel * dt).clamp(Vector2.ZERO, field)
	if hero_aim != m.pos:
		m.facing = (hero_aim - m.pos).normalized()
	if hero_attack and m.cooldown <= 0.0:
		if m.weapon == "ranged" and m.ammo > 0:
			var aim_at := RTSoldier.new()
			aim_at.pos = hero_aim
			_shoot(m, aim_at)
		else:
			# a swing: the nearest enemy in a 120° arc within reach
			var reach := float(r["weapons"][m.weapon]["reach"]) + 2.0 * float(r["radius"]) + 4.0
			var best: RTSoldier = null
			for e in _near(m.pos, reach):
				if e.side != m.side and e.alive and not e.gone and m.facing.dot((e.pos - m.pos).normalized()) > 0.5:
					if best == null or e.pos.distance_squared_to(m.pos) < best.pos.distance_squared_to(m.pos):
						best = e
			m.cooldown = float(r["weapons"][m.weapon]["cooldown"])
			if best != null:
				_blow(m, best)


func _flee_step(m: RTSoldier, dt: float) -> void:
	var edge := Vector2(-50.0 if m.side == 0 else field.x + 50.0, m.pos.y)
	_move_toward(m, edge, dt)
	if m.pos.x < 0.0 or m.pos.x > field.x:
		m.gone = true # off the field: alive, and out of the battle


func _move_toward(m: RTSoldier, p: Vector2, dt: float) -> void:
	var sp := float(r["speed"]["mounted" if m.mounted else "foot"])
	if m.mounted:
		sp *= float(terrain.get("mounted", 1.0))
	var d := p - m.pos
	if d.length() < 2.0:
		m.vel = m.vel * 0.5
		return
	m.vel = m.vel.lerp(d.normalized() * minf(sp, d.length() / maxf(dt, 0.001)), minf(1.0, dt * 6.0))
	m.pos += m.vel * dt
	m.pos.y = clampf(m.pos.y, 0.0, field.y)
	if not m.fleeing:
		m.pos.x = clampf(m.pos.x, 0.0, field.x)


func _nearest_enemy(m: RTSoldier) -> RTSoldier:
	var best: RTSoldier = null
	var bd := INF
	for e in soldiers:
		if e.side != m.side and e.active():
			var d := e.pos.distance_squared_to(m.pos)
			if d < bd:
				bd = d
				best = e
	return best


# --- blows and arrows --------------------------------------------------------------

func _strike(m: RTSoldier, t: RTSoldier) -> void:
	if m.cooldown > 0.0:
		return
	m.cooldown = float(r["weapons"][m.weapon]["cooldown"]) * rng.randf_range(0.85, 1.15)
	_blow(m, t)


func _blow(m: RTSoldier, t: RTSoldier) -> void:
	var def := _def_of(t)
	var hit := clampf(m.atk / (m.atk + def), float(r["hit"]["min"]), float(r["hit"]["max"]))
	if rng.randf() > hit:
		return
	var wr: Dictionary = r["weapons"][m.weapon]
	var k := float(wr["damage"])
	if m.mounted and m.vel.length() >= float(r["charge"]["min_speed"]):
		k *= float(r["charge"]["bonus"])
	if m.weapon == "polearm" and t.mounted:
		k *= float(wr["vs_riders"])
	_hurt(t, m.atk * float(r["damage"]["per_atk"]) * k * _armour(def) * rng.randf_range(0.7, 1.3))


func _def_of(t: RTSoldier) -> float:
	var d := t.def
	if t.shield and t.side < 2 and t.group in orders[t.side] and orders[t.side][t.group]["formation"] == "shieldwall":
		d += float(r["formations"]["shieldwall"]["def_bonus"])
	return d


func _armour(def: float) -> float:
	var ak := float(r["damage"]["armour_k"])
	return ak / (ak + def)


func _shoot(m: RTSoldier, t: RTSoldier) -> void:
	var wr: Dictionary = r["weapons"]["ranged"]
	if m.cooldown > 0.0 or m.ammo <= 0:
		return
	m.cooldown = float(wr["reload"]) * rng.randf_range(0.85, 1.15)
	m.ammo -= 1
	var lead := t.vel * (m.pos.distance_to(t.pos) / float(wr["arrow_speed"]))
	var aim := (t.pos + lead - m.pos).normalized().rotated(rng.randf_range(-0.06, 0.06))
	arrows.append({"pos": m.pos, "vel": aim * float(wr["arrow_speed"]), "side": m.side,
		"dmg": m.atk * float(r["damage"]["per_atk"]) * float(wr["arrow_damage"]), "left": float(wr["range"]) * 1.2})


func _arrows_step(dt: float) -> void:
	var rad := float(r["radius"])
	for a in arrows.duplicate():
		var v: Vector2 = a["vel"]
		var p: Vector2 = a["pos"] + v * dt
		a["pos"] = p
		a["left"] = float(a["left"]) - v.length() * dt
		var hit := false
		for e in _near(p, rad + 4.0):
			if e.side != int(a["side"]) and e.alive and not e.gone and e.pos.distance_to(p) <= rad:
				var from_front: bool = e.facing.dot(-v.normalized()) > 0.3
				var block := 0.0
				if e.shield and from_front:
					block = float(r["shield_block"]["wall" if orders[e.side].get(e.group, {}).get("formation", "") == "shieldwall" else "front"])
				if rng.randf() >= block:
					_hurt(e, float(a["dmg"]) * _armour(_def_of(e)) * rng.randf_range(0.7, 1.3))
				hit = true
				break
		if hit or float(a["left"]) <= 0.0:
			arrows.erase(a)


func _hurt(t: RTSoldier, dmg: float) -> void:
	t.hp -= dmg
	if t.hp <= 0.0 and t.alive:
		_fall(t)


## A man falls: taken from his group at once, dead or only wounded.
func _fall(t: RTSoldier) -> void:
	t.alive = false
	t.gone = true
	if t == hero:
		log.append("You are struck down! Your men fight on without you.")
		return
	var g: Group = groups[t.side]
	if rng.randf() < _wound_p[t.side]:
		g.wound(t.key, 1)
		hurt[t.side] += 1
	else:
		g.remove_men(units, t.key, 1)
	lost[t.side] += 1
	morale[t.side] -= float(r["morale"]["per_loss"]) / maxf(1.0, start_men[t.side])


# --- spirits -----------------------------------------------------------------------

func _morale_step(dt: float) -> void:
	_flee_tick += dt
	if _flee_tick < 1.0:
		return
	_flee_tick = 0.0
	var mr: Dictionary = r["morale"]
	for s in 2:
		var rout := float(mr["rout_at"])
		if morale[s] >= rout:
			continue
		var p := float(mr["flee_chance"]) * (1.0 - maxf(0.0, morale[s]) / rout) + 0.1
		for m in soldiers:
			if m.side == s and m.active() and m != hero and rng.randf() < p:
				m.fleeing = true


# --- the end -----------------------------------------------------------------------

func _check_end() -> void:
	var broken := [false, false]
	for s in 2:
		var left := 0
		for k in reserve[s]:
			left += int(reserve[s][k])
		broken[s] = _active_count(s) == 0 and (left == 0 or morale[s] < float(r["morale"]["rout_at"]))
	if broken[0] or broken[1]:
		var loser := 0 if broken[0] else 1
		if broken[0] and broken[1]:
			loser = 0 if morale[0] < morale[1] else 1
		finish(1 - loser, loser)
	elif time > 900.0:
		finish(-1, -1)


## The battle ends: the beaten side runs, and the victors cut down what they can.
func finish(winner: int, routed: int, retreat := false) -> void:
	if state == "done":
		return
	state = "done"
	var line := ""
	if routed >= 0:
		var res := Battle.pursue(groups[routed], groups[1 - routed], units, rng)
		lost[routed] += res[0]
		hurt[routed] += res[1]
		line = ("Your men break and run; %d more fall in the rout." if routed == 0 else "They break and run; %d more fall in the rout.") % res[0]
	else:
		line = "Both sides draw off."
	log.append(line)
	report = {"winner": winner, "lost": lost, "wounded": hurt, "routed": routed, "terrain": terrain.get("name", ""),
		"log": log, "start": start_men, "retreat": retreat}


## The player calls the retreat: his men leave the field, the enemy holds it.
func retreat() -> void:
	finish(1, 0, true)


# --- neighbours --------------------------------------------------------------------

const CELL := 32.0


func _rehash() -> void:
	_hash.clear()
	for m in soldiers:
		if m.gone:
			continue
		var c := Vector2i(int(m.pos.x / CELL), int(m.pos.y / CELL))
		if not _hash.has(c):
			_hash[c] = []
		_hash[c].append(m)


func _near(p: Vector2, radius: float) -> Array:
	var out := []
	var c0 := Vector2i(int((p.x - radius) / CELL), int((p.y - radius) / CELL))
	var c1 := Vector2i(int((p.x + radius) / CELL), int((p.y + radius) / CELL))
	for x in range(c0.x, c1.x + 1):
		for y in range(c0.y, c1.y + 1):
			for m in _hash.get(Vector2i(x, y), []):
				out.append(m)
	return out


## Men don't stand inside each other.
func _separate() -> void:
	var rad := float(r["radius"]) * 2.0
	for m in soldiers:
		if m.gone:
			continue
		for o: RTSoldier in _near(m.pos, rad):
			if o == m or o.gone:
				continue
			var d: Vector2 = m.pos - o.pos
			var l: float = d.length()
			if l < rad and l > 0.01:
				m.pos += d / l * (rad - l) * 0.5

class_name RTSim
extends RefCounted
## A real-time battle, seen from above (rules in data/battle/realtime.json; the view is RTView).
##
## Side 0 is the player's band, side 1 the enemy. Men are circles with a sword (melee), a
## spear (polearm) or a bow (ranged), sorted into groups by class (infantry, cavalry,
## missile, missile cavalry). Each group follows an order (move, follow, hold, charge), a
## formation (line, loose, shield wall, square, wedge) and fire control (fire at will or
## hold fire, skirmish). The player's hero moves and strikes as the player says (hero_move,
## hero_aim, hero_attack); with hero_ai he fights on his own (tests). This is one clash of a
## battle (RTBattle): each side fields the men picked for it, up to its share of
## max_on_field (field_caps), and nobody else comes. Each fallen man is taken from his group
## at once (dead, or wounded); a side whose men have all fallen or run loses the clash.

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
var kills := {} # "side group>enemy group blade|arrow front|flank|rear" -> men felled; for tests/rt_trace.gd

var hero: RTSoldier
var hero_ai := false
var hero_move := Vector2.ZERO
var hero_aim := Vector2.ZERO
var hero_attack := false

var commanders := [null, null] # side -> RTCommander, or null where the player commands
var under_fire := [0.0, 0.0] # arrows that struck each side lately (fades)
var _gear_next := {} # "side|key" -> how many of that stack have taken their gear
var _wound_p := [0.4, 0.4]
var _hash := {}
var _flee_tick := 0.0
var _skirmish_keep := 0.6
var _flip := false
var _sw_speed := 0.5


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _rules


## `picks`: for each side, unit key -> men to field (empty: picked by pick_auto).
func setup(me: Group, foe: Group, p_units: UnitDB, world: WorldData, p_rng: RandomNumberGenerator, player: Hero = null, picks: Array = [{}, {}]) -> void:
	r = rules()
	units = p_units
	rng = p_rng
	groups = [me, foe]
	field = Vector2(float(r["field"][0]), float(r["field"][1]))
	_skirmish_keep = float(r["skirmish_keep"])
	_sw_speed = float(r["formations"]["shieldwall"]["speed"])
	terrain = Battle.terrain_at(world, (me.pos + foe.pos) * 0.5) if world != null else {"name": "open ground", "ranged": 1.0, "mounted": 1.0}
	cap = field_caps(me.fit_count(), foe.fit_count())
	var fielded := [{}, {}]
	for s in 2:
		var g: Group = groups[s]
		fielded[s] = picks[s] if s < picks.size() and not (picks[s] as Dictionary).is_empty() else pick_auto(g, int(cap[s]))
		start_men[s] = 0
		for k in fielded[s]:
			start_men[s] += mini(int(fielded[s][k]), g.fit(k))
		_wound_p[s] = Battle.wound_share(g)
		morale[s] = float(r["morale"]["start"]) * Battle.start_morale(g, units)
		for gr in GROUPS:
			orders[s][gr] = {"order": "hold", "formation": "line", "fire": true, "skirmish": false,
				"anchor": _home(s, gr), "facing": Vector2.RIGHT if s == 0 else Vector2.LEFT}
	if player != null:
		hero = _make_hero(player)
		soldiers.append(hero)
		# when the hero fights on his own (hero_ai), he charges
		orders[0]["hero"] = {"order": "charge", "formation": "loose", "fire": true, "skirmish": false, "anchor": hero.pos, "facing": Vector2.RIGHT}
	commanders[1] = RTCommanders.make(RTCommanders.for_army(units, fielded[1], foe.leader()))
	for s in 2:
		for k in fielded[s]:
			for i in mini(int(fielded[s][k]), groups[s].fit(k)):
				soldiers.append(_make(s, k))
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

## How many men each side may field, out of max_on_field: shares by numbers raised to
## field_share_power (0.5: ten times the men field about three times as many), never more
## than a side has; what one side can't fill goes to the other.
static func field_caps(n0: int, n1: int) -> Array:
	var rr := rules()
	var most := int(rr["max_on_field"])
	var p := float(rr["field_share_power"])
	var w0 := pow(float(n0), p)
	var w1 := pow(float(n1), p)
	var c0 := mini(n0, roundi(most * w0 / maxf(0.001, w0 + w1)))
	var c1 := mini(n1, most - c0)
	c0 = mini(n0, most - c1)
	return [c0, c1]


## Up to n men of a group's fit men, each stack by its share (at least one of each in turn).
static func pick_auto(g: Group, n: int) -> Dictionary:
	var left := {}
	var total := 0
	for k in g.troops:
		if g.fit(k) > 0:
			left[k] = g.fit(k)
			total += g.fit(k)
	var out := {}
	n = mini(n, total)
	if n <= 0:
		return out
	# by share first, then one at a time round the stacks for what rounding left
	var got := 0
	for k in left:
		var c := mini(int(left[k]), int(floor(float(n) * int(left[k]) / total)))
		if c > 0:
			out[k] = c
			got += c
	while got < n:
		for k in left:
			if got >= n:
				break
			if int(out.get(k, 0)) < int(left[k]):
				out[k] = int(out.get(k, 0)) + 1
				got += 1
	return out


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
		m.shield_def = units.item_power(units.shield()) * 0.6
		m.def += m.shield_def
	m.hp = float(units.hp(k))
	m.max_hp = m.hp
	if m.weapon == "ranged":
		m.ammo = int(r["weapons"]["ranged"]["ammo"])
	_fit_out(m)
	var home: Vector2 = orders[s][m.group]["anchor"]
	m.pos = home + Vector2(rng.randf_range(-30, 30), rng.randf_range(-60, 60))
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
	_fit_out(m)
	m.pos = Vector2(170.0, field.y * 0.5)
	return m


## What doesn't change about a man during the battle: his reach, his range, his speed.
func _fit_out(m: RTSoldier) -> void:
	m.reach = float(r["weapons"][m.weapon]["reach"]) + 2.0 * float(r["radius"])
	m.shot = float(r["weapons"]["ranged"]["range"]) * float(terrain.get("ranged", 1.0)) if m.weapon == "ranged" else 0.0
	m.speed = float(r["speed"]["mounted" if m.mounted else "foot"]) * (float(terrain.get("mounted", 1.0)) if m.mounted else 1.0)


func _side_name(s: int) -> String:
	return groups[s].name if s < groups.size() and groups[s].name != "" else ("Your men" if s == 0 else "The enemy")


# --- orders ------------------------------------------------------------------------

## Gives an order to groups of a side: "move" (to `at`), "follow", "hold", "charge".
func order(s: int, which: Array, what: String, at := Vector2.ZERO) -> void:
	for gr in which:
		var o: Dictionary = orders[s][gr]
		o["order"] = what
		o.erase("target")
		match what:
			"engage": # charge one enemy group (at = Vector2(group index, 0))
				o["target"] = RTSim.GROUPS[int(at.x)]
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


# --- the step ----------------------------------------------------------------------

func step(dt: float) -> void:
	if state == "done":
		return
	time += dt
	if hero_ai and commanders[0] == null: # the hero fighting on his own: his men get a commander too
		commanders[0] = RTCommanders.make(RTCommanders.LATEST)
	for side in 2:
		if commanders[side] != null:
			commanders[side].think(self, side, dt)
	_rehash()
	_slots()
	# every other step the other way round, so neither side always moves (and strikes) first
	_flip = not _flip
	var n := soldiers.size()
	for i in n:
		var m: RTSoldier = soldiers[n - 1 - i if _flip else i]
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
	if int(time * 30.0) % 90 == 0:
		soldiers = soldiers.filter(func(m: RTSoldier) -> bool: return not m.gone)
	_morale_step(dt)
	_check_end()


func _active_count(s: int) -> int:
	if _count_at != time:
		_count_at = time
		_counts = [0, 0]
		for m in soldiers:
			if m.active() and m != hero:
				_counts[m.side] += 1
	return int(_counts[s])


var _counts := [0, 0]
var _count_at := -1.0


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
		m.target = _nearest_enemy(m, o.get("target", ""))
		m.threat = (_nearest_enemy(m) if o.has("target") else m.target) if o["skirmish"] else null
	var t := m.target
	var dist := m.pos.distance_to(t.pos) if t != null else INF
	var shooter := m.ammo > 0 and m.shot > 0.0
	var want := m.slot
	var attacking: bool = o["order"] == "charge" or o["order"] == "engage"
	if t != null and shooter and o["fire"] and dist <= m.shot:
		# skirmishers keep their distance from the nearest enemy; others shoot from where they are
		var th := m.threat if m.threat != null and m.threat.active() else t
		if o["skirmish"] and m.pos.distance_to(th.pos) < m.shot * _skirmish_keep:
			want = m.pos + (m.pos - th.pos).normalized() * 60.0
		elif attacking:
			want = m.pos
		_shoot(m, t)
	elif t != null and (attacking or dist <= m.reach + 25.0 or (not shooter and m.shot > 0.0 and dist < 120.0)):
		want = t.pos
		if dist <= m.reach:
			want = m.pos
			_strike(m, t)
	_move_toward(m, want, dt, o["formation"] == "shieldwall")
	if t != null and dist < 200.0:
		m.facing = (t.pos - m.pos) / maxf(dist, 0.01)
	elif m.vel.length_squared() > 25.0:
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


func _move_toward(m: RTSoldier, p: Vector2, dt: float, wall := false) -> void:
	var sp := m.speed * (_sw_speed if wall and not m.fleeing else 1.0)
	var d := p - m.pos
	var l := d.length()
	if l < 2.0:
		m.vel *= 0.5
		return
	m.vel = m.vel.lerp(d / l * minf(sp, l / maxf(dt, 0.001)), minf(1.0, dt * 6.0))
	m.pos += m.vel * dt
	m.pos.y = clampf(m.pos.y, 0.0, field.y)
	if not m.fleeing:
		m.pos.x = clampf(m.pos.x, 0.0, field.x)


func _nearest_enemy(m: RTSoldier, only := "") -> RTSoldier:
	if only != "":
		var t := _nearest_enemy_in(m, only)
		if t != null:
			return t
	# look through the grid in widening rings first; the whole field only if nobody is near
	var radius := 48.0
	while radius <= 96.0:
		var best: RTSoldier = null
		var bd := INF
		for e in _near(m.pos, radius):
			if e.side != m.side and e.active():
				var d: float = e.pos.distance_squared_to(m.pos)
				if d < bd:
					bd = d
					best = e
		if best != null and bd <= radius * radius:
			return best
		radius *= 2.0
	var far: RTSoldier = null
	var fd := INF
	for e in soldiers:
		if e.side != m.side and e.active():
			var d := e.pos.distance_squared_to(m.pos)
			if d < fd:
				fd = d
				far = e
	return far


func _nearest_enemy_in(m: RTSoldier, gr: String) -> RTSoldier:
	var best: RTSoldier = null
	var bd := INF
	for e in soldiers:
		if e.side != m.side and e.group == gr and e.active():
			var d := e.pos.distance_squared_to(m.pos)
			if d < bd:
				bd = d
				best = e
	return best


# --- what a commander can see -------------------------------------------------------

## {men, power, ranged (power of its bows), centre (where most of it stands), ammo (share
## left), engaged (men within reach of the enemy they fight)} for a side's group.
func group_info(s: int, gr: String) -> Dictionary:
	var ck := "%d|%s" % [s, gr]
	if _info_at == time and _info.has(ck):
		return _info[ck]
	if _info_at != time:
		_info.clear()
		_info_at = time
	_info[ck] = _group_info(s, gr)
	return _info[ck]


var _info := {}
var _info_at := -1.0


func _group_info(s: int, gr: String) -> Dictionary:
	var men := 0
	var power := 0.0
	var ranged := 0.0
	var xs: Array[float] = []
	var ys: Array[float] = []
	var ammo := 0
	var ammo_max := 0
	var engaged := 0
	for m in soldiers:
		if m.side == s and m.group == gr and m.active():
			men += 1
			var p := (m.atk + m.def) * m.hp / 60.0 * (1.4 if m.mounted else 1.0)
			power += p
			if m.weapon == "ranged":
				ranged += p
				ammo += m.ammo
				ammo_max += int(r["weapons"]["ranged"]["ammo"])
			xs.append(m.pos.x)
			ys.append(m.pos.y)
			if m.target != null and m.target.active() and m.pos.distance_to(m.target.pos) <= m.reach + 12.0:
				engaged += 1
	# the middle man's place, not the average: a fresh wave at the edge doesn't drag the
	# group's centre away from where most of it fights
	var c: Vector2 = orders[s][gr]["anchor"] if gr in orders[s] else Vector2.ZERO
	if men > 0:
		xs.sort()
		ys.sort()
		c = Vector2(xs[men / 2], ys[men / 2])
	return {"men": men, "power": power, "ranged": ranged, "centre": c, "engaged": engaged,
		"ammo": float(ammo) / ammo_max if ammo_max > 0 else 0.0}


## The nearest enemy man to a point, and how far.
func nearest_enemy_to(s: int, p: Vector2) -> Array:
	var radius := 96.0
	while radius <= 96.0:
		var b: RTSoldier = null
		var d2 := INF
		for e in _near(p, radius):
			if e.side != s and e.active():
				var d: float = e.pos.distance_to(p)
				if d < d2:
					d2 = d
					b = e
		if b != null and d2 <= radius:
			return [b, d2]
		radius *= 2.0
	var best: RTSoldier = null
	var bd := INF
	for e in soldiers:
		if e.side != s and e.active():
			var d := e.pos.distance_to(p)
			if d < bd:
				bd = d
				best = e
	return [best, bd]


func side_power(s: int) -> float:
	var p := 0.0
	for gr in GROUPS:
		p += float(group_info(s, gr)["power"])
	return p


# --- blows and arrows --------------------------------------------------------------

func _strike(m: RTSoldier, t: RTSoldier) -> void:
	if m.cooldown > 0.0:
		return
	m.cooldown = float(r["weapons"][m.weapon]["cooldown"]) * rng.randf_range(0.85, 1.15)
	_blow(m, t)


func _blow(m: RTSoldier, t: RTSoldier) -> void:
	var from := _quarter(t, m.pos)
	var def := _def_of(t, m.mounted, from)
	var hit := clampf(m.atk / (m.atk + def), float(r["hit"]["min"]), float(r["hit"]["max"]))
	if rng.randf() > hit:
		return
	var wr: Dictionary = r["weapons"][m.weapon]
	var k := float(wr["damage"])
	if m.mounted and m.vel.length() >= float(r["charge"]["min_speed"]):
		k *= float(r["charge"]["bonus"])
		if _form_of(m) == "wedge":
			k *= float(r["formations"]["wedge"]["charge"])
	if m.weapon == "polearm" and t.mounted:
		k *= float(wr["vs_riders"])
	_hurt(t, m.atk * float(r["damage"]["per_atk"]) * k * _armour(def) * rng.randf_range(0.7, 1.3), m.group, "blade", from)


## Where a blow from `p` falls on a man: "front", "flank" or "rear" (a square has no flank
## and no rear).
func _quarter(t: RTSoldier, p: Vector2) -> String:
	if _form_of(t) == "square" or p == t.pos:
		return "front"
	var dot := t.facing.dot((p - t.pos).normalized())
	var fr: Dictionary = r["from"]
	if dot > float(fr["front_arc"]):
		return "front"
	return "rear" if dot < float(fr["rear_arc"]) else "flank"


## A man's defence against a blow from `from`: his own (less on the flank, less still from
## behind, where his shield helps less or not at all), a standing shield wall's (from the
## front), a square's against riders.
func _def_of(t: RTSoldier, against_rider := false, from := "front") -> float:
	var d := t.def
	var form := _form_of(t)
	if from != "front":
		var k: Dictionary = r["from"][from]
		d = (t.def - t.shield_def) * float(k["def"]) + t.shield_def * float(k["shield"])
	elif t.shield and form == "shieldwall" and t.vel.length() < 20.0:
		d += float(r["formations"]["shieldwall"]["def_bonus"])
	if against_rider and form == "square":
		d += float(r["formations"]["square"]["vs_riders"])
	return d


func _form_of(t: RTSoldier) -> String:
	return orders[t.side][t.group]["formation"] if t.group in orders[t.side] else ""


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
		"dmg": m.atk * float(r["damage"]["per_atk"]) * float(wr["arrow_damage"]), "left": float(wr["range"]) * 1.2, "by": m.group})


func _arrows_step(dt: float) -> void:
	var rad := float(r["radius"])
	for side in 2:
		under_fire[side] *= pow(0.7, dt) # fades over a few seconds
	for a in arrows.duplicate():
		var v: Vector2 = a["vel"]
		var p: Vector2 = a["pos"] + v * dt
		a["pos"] = p
		a["left"] = float(a["left"]) - v.length() * dt
		var hit := false
		for e in _near(p, rad + 4.0):
			if e.side != int(a["side"]) and e.alive and not e.gone and e.pos.distance_to(p) <= rad:
				var from := _quarter(e, p - v)
				var block := 0.0
				if e.shield and from != "rear":
					block = float(r["shield_block"]["wall" if from == "front" and _form_of(e) == "shieldwall" and e.vel.length() < 20.0 else "front"])
					if from == "flank":
						block *= 0.5
				under_fire[e.side] += 1.0
				if rng.randf() >= block:
					_hurt(e, float(a["dmg"]) * _armour(_def_of(e, false, from)) * rng.randf_range(0.7, 1.3), a["by"], "arrow", from)
				hit = true
				break
		if hit or float(a["left"]) <= 0.0:
			arrows.erase(a)


func _hurt(t: RTSoldier, dmg: float, by := "", how := "", from := "front") -> void:
	t.hp -= dmg
	if t.hp <= 0.0 and t.alive:
		_fall(t, from)
		if by != "":
			var k := "%d %s>%s %s %s" % [1 - t.side, by, t.group, how, from]
			kills[k] = int(kills.get(k, 0)) + 1


## A man falls: taken from his group at once, dead or only wounded.
func _fall(t: RTSoldier, from := "front") -> void:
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
	var k := 1.0 if from == "front" else float(r["from"][from]["morale"])
	morale[t.side] -= float(r["morale"]["per_loss"]) * k / maxf(1.0, start_men[t.side])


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
		broken[s] = _active_count(s) == 0
	if broken[0] or broken[1]:
		var loser := 0 if broken[0] else 1
		if broken[0] and broken[1]:
			loser = 0 if morale[0] < morale[1] else 1
		finish(1 - loser, loser)
	elif time > 900.0:
		finish(-1, -1)


## The clash ends: the beaten side's men run (RTBattle decides whether the battle goes on).
func finish(winner: int, routed: int, retreat := false) -> void:
	if state == "done":
		return
	state = "done"
	if routed >= 0:
		log.append("Your men break and run." if routed == 0 else "They break and run.")
	else:
		log.append("Both sides draw off.")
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


## Men don't stand inside each other: pairs in the same or neighbouring cells push apart.
func _separate() -> void:
	var rad := float(r["radius"]) * 2.0
	var rad2 := rad * rad
	for c: Vector2i in _hash:
		var here: Array = _hash[c]
		for dx in [0, 1]:
			for dy in [-1, 0, 1]:
				if dx == 0 and dy == -1:
					continue
				var other: Array = here if dx == 0 and dy == 0 else _hash.get(c + Vector2i(dx, dy), [])
				if other.is_empty():
					continue
				for i in here.size():
					var m: RTSoldier = here[i]
					var j0: int = i + 1 if other == here else 0
					for j in range(j0, other.size()):
						var o: RTSoldier = other[j]
						var d: Vector2 = m.pos - o.pos
						var l2: float = d.length_squared()
						if l2 < rad2 and l2 > 0.0001:
							var l := sqrt(l2)
							var push: Vector2 = d / l * (rad - l) * 0.5
							m.pos += push
							o.pos -= push

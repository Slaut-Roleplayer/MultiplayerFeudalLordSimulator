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
var ground: BattleTerrain # heights, woods, marsh
var field_kind := "" # set before setup to force a kind of ground (tests); else by the map
var field_rough := false
var field_river := -1 # the river's class through the field (0: none); -1: by the map
var field_seed := -1
var _g := {} # realtime.json "ground"
var field := Vector2(1800, 1100)
var soldiers: Array[RTSoldier] = []
var arrows: Array[Dictionary] = [] # {pos, vel, side, dmg, left}
var cap := [0, 0]
var orders := [{}, {}] # side -> group -> {order, formation, fire, skirmish, anchor, facing}
var morale := [70.0, 70.0]
var start_men := [0, 0]
var lost := [0, 0]
var hurt := [0, 0]
var horses_lost := [0, 0]
var last_struck: RTSoldier = null # whom the last blow fell on (hit or not) # riders unhorsed: their horses killed under them
var time := 0.0
var state := "fighting" # fighting, done
var report := {}
var log: Array[String] = []
var landed: Array[Vector3] = [] # arrows stuck in the ground: x, y and the way they flew (angle)
var events: Array[Dictionary] = [] # {kind, pos} since the screen last took them: hit, block, shot, charge, run_in
var kills := {} # "side group>enemy group blade|arrow front|flank|rear" -> men felled; for tests/rt_trace.gd

var hero: RTSoldier
var hero_ai := false
var hero_move := Vector2.ZERO
var hero_aim := Vector2.ZERO
var hero_attack := false
var hero_guard := false # the player is on the battle map: the hero stands and fights whoever comes in reach
var swing_at := -10.0 # when the hero last swung (for the screen)

var commanders := [null, null] # side -> RTCommander, or null where the player commands
var under_fire := [0.0, 0.0] # arrows that struck each side lately (fades)
var _gear_next := {} # "side|key" -> how many of that stack have taken their gear
var _wound_p := [0.4, 0.4]
var _hash := {}
var _flee_tick := 0.0
var _skirmish_keep := 0.6
var _flip := false
var _tree_stop := 0.15
var _sw_speed := 0.5
var _unit := 0.545
var _deployed := false
var _alive := [[], []] # each side's men still fighting, this step (_rehash)
var viewer := -1 # the side whose commander is thinking: what it is told is what its men see
var _memory := 3.0
var _see_all := false
var _last_seen := {} # "viewer|side|group" -> where a group was last seen # the commanders have placed their men (first step)
var _ford := 0.4
const LEVEL_LOOK := 30.0 # metres an assaulting man looks for an enemy at his own height
var _reach_up := 1.3 # men further apart in height than this can't strike each other (one on a wall, one below)
var siege: SiegeField # the besieged settlement, when this is an assault (ground.siege)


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
	var at := (me.pos + foe.pos) * 0.5
	if ground == null: # else the battle made it already (RTBattle, the same for every clash)
		var kr := BattleTerrain.kind_at(world, at)
		if field_kind == "":
			field_kind = kr[0]
			field_rough = kr[1]
		if field_river < 0:
			field_river = kr[2]
		if field_seed < 0:
			field_seed = int(at.x) * 7919 + int(at.y) * 104729
		ground = BattleTerrain.make(field_kind, field_rough, field, field_seed, field_river)
	field_kind = ground.kind
	field_rough = ground.rough
	siege = ground.siege
	field_river = ground.river
	_g = r["ground"]
	_unit = float(r["dist_unit"])
	_ford = float(r["fields"]["river"]["ford"])
	_memory = float(r["sight"]["memory"])
	_see_all = bool(r["sight"].get("commanders_see_all", false))
	_tree_stop = float(_g["tree_stop"])
	terrain = {"name": ("hilly " if field_rough else "") + field_kind + (" by a river" if field_river > 0 else ""), "kind": field_kind, "rough": field_rough, "river": field_river}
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
	var general := RTCommanders.for_army(units, fielded[1], foe.leader())
	commanders[1] = RTCommanders.make(general)
	log.append("They are led by %s." % RTCommanders.describe(general))
	for s in 2:
		for k in fielded[s]:
			for i in mini(int(fielded[s][k]), groups[s].fit(k)):
				soldiers.append(_make(s, k))
	# every man in his place in his group's formation
	for s in 2:
		for gr in GROUPS:
			deploy(s, [gr], _home(s, gr))
	log.append("The battle is joined on %s." % terrain.get("name", "open ground"))


## Where a group stands at the start: infantry in the middle, archers before them, riders
## on the wings.
func _home(s: int, gr: String) -> Vector2:
	var apart := float(r["start_apart"])
	var x := field.x * 0.5 + (-apart if s == 0 else apart) * 0.5
	var ahead := 40.0 if s == 0 else -40.0
	var y := field.y * 0.5
	match gr:
		"missile":
			return Vector2(x + ahead, y)
		"cavalry":
			return Vector2(x - ahead * 0.5, y - 250.0)
		"missile_cavalry":
			return Vector2(x - ahead * 0.5, y + 250.0)
	return Vector2(x, y)


## A distance as the commanders wrote it (in the old pixels), in metres (realtime.json
## dist_unit).
func u(old: float) -> float:
	return old * _unit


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
	m.armour = units.item_kind(gear[1]) if gear[1] != "" else ""
	if m.shield:
		m.shield_def = units.item_power(units.shield()) * 0.6
		m.def += m.shield_def
	m.hp = float(units.hp(k))
	m.max_hp = m.hp
	_horse_up(m)
	if m.weapon == "ranged":
		m.ammo = int(r["weapons"]["ranged"]["ammo"])
	_fit_out(m)
	var home: Vector2 = orders[s][m.group]["anchor"]
	m.pos = home + Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3))
	m.facing = Vector2.RIGHT if s == 0 else Vector2.LEFT
	m.heading = m.facing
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
	m.weapon = units.item_kind(w) if w != "" else "unarmed" # no weapon: his fists
	if not m.weapon in ["melee", "polearm", "ranged", "unarmed"]:
		m.weapon = "melee"
	m.atk = float(hr["atk"]) + units.item_power(w) + float(hr["per_strength"]) * h.attribute("strength")
	m.def = float(hr["def"]) + units.item_power(h.equipment.get("armour", "")) + float(hr["per_agility"]) * h.attribute("agility")
	m.armour = units.item_kind(h.equipment.get("armour", "")) if h.equipment.get("armour", "") != "" else ""
	m.mounted = h.equipment.get("mount", "") != ""
	m.hp = float(hr["hp"])
	m.max_hp = m.hp
	_horse_up(m)
	m.ammo = int(r["weapons"]["ranged"]["ammo"]) if m.weapon == "ranged" else 0
	_fit_out(m)
	m.pos = _home(0, "infantry") - Vector2(30.0, 0.0)
	return m


## A horse goes where it is going, nose first: its heading turns toward its way at most
## body.horse.turn degrees a second (its rider may look and strike any way).
func _turn_horse(m: RTSoldier, dt: float) -> void:
	if m.vel.length_squared() < 0.25:
		return
	var want := m.vel.angle()
	var now := m.heading.angle()
	var most := deg_to_rad(float(r["body"]["horse"]["turn"])) * dt
	m.heading = Vector2.from_angle(now + clampf(angle_difference(now, want), -most, most))


## Which way a man's body lies on the ground: a rider's, his horse's heading.
static func body_dir(m: RTSoldier) -> Vector2:
	return m.heading if m.mounted else m.facing


## A rider's horse: its own life (body.horse.hp).
func _horse_up(m: RTSoldier) -> void:
	m.horse_hp = float(r["body"]["horse"]["hp"]) if m.mounted else 0.0
	m.horse_max_hp = m.horse_hp


## Half the length (along his facing) and half the width of what a man takes up on the
## ground: a man on foot his body (body.foot), a rider his horse (body.horse).
func half_box(m: RTSoldier) -> Vector2:
	var b: Dictionary = r["body"]["horse" if m.mounted else "foot"]
	return Vector2(float(b["length"]), float(b["width"])) * 0.5


## What doesn't change about a man during the battle: his reach, his range, his speed.
func _fit_out(m: RTSoldier) -> void:
	m.reach = float(r["weapons"][m.weapon]["reach"]) + 2.0 * float(r["radius"])
	m.shot = float(r["weapons"]["ranged"]["range"]) if m.weapon == "ranged" else 0.0
	m.speed = float(r["speed"]["mounted" if m.mounted else "foot"])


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


## Before the fighting starts (time 0): groups placed at once anywhere in their side's half
## (short of the middle by deploy_margin), facing the enemy.
func deploy(s: int, which: Array, at: Vector2) -> Vector2:
	var half := field.x * 0.5 - float(r["deploy_margin"])
	at.x = clampf(at.x, 10.0, half) if s == 0 else clampf(at.x, field.x - half, field.x - 10.0)
	at.y = clampf(at.y, 10.0, field.y - 10.0)
	if ground.deep(at):
		return at
	for gr in which:
		var o: Dictionary = orders[s][gr]
		o["anchor"] = at
		o["facing"] = Vector2.RIGHT if s == 0 else Vector2.LEFT
		var men: Array[RTSoldier] = []
		for m in soldiers:
			if m.side == s and m.group == gr and m.active():
				men.append(m)
		var places := shape(o["formation"], men.size(), at, o["facing"], men[0].mounted if not men.is_empty() else false)
		for i in men.size():
			men[i].pos = places[i]
			men[i].slot = places[i]
			men[i].vel = Vector2.ZERO
		if s == 0 and hero != null and gr == "infantry" and not hero_ai:
			hero.pos = at - o["facing"] * 6.0
	return at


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
		if m.side != s and m.active() and (viewer != s or knows(s, m)):
			c += m.pos
			n += 1
	return c / n if n > 0 else _home(1 - s, "infantry")


# --- the step ----------------------------------------------------------------------

func step(dt: float) -> void:
	if state == "done":
		return
	time += dt
	if hero_ai and commanders[0] == null: # the hero fighting on his own: his men get a commander too
		commanders[0] = RTCommanders.make(RTCommanders.LATEST)
	if not _deployed:
		_deployed = true
		for side in 2:
			if commanders[side] != null:
				commanders[side].deploy(self, side)
	var t0 := Time.get_ticks_usec()
	for side in 2:
		if commanders[side] != null:
			viewer = -1 if _see_all else side
			commanders[side].think(self, side, dt)
	viewer = -1
	_prof("think", t0)
	t0 = Time.get_ticks_usec()
	_rehash()
	_slots()
	_prof("slots", t0)
	t0 = Time.get_ticks_usec()
	# every other step the other way round, so neither side always moves (and strikes) first
	_flip = not _flip
	var n := soldiers.size()
	for i in n:
		var m: RTSoldier = soldiers[n - 1 - i if _flip else i]
		if m.gone:
			continue
		m.cooldown = maxf(0.0, m.cooldown - dt)
		if m.stun > 0.0:
			m.stun -= dt
			m.vel *= 0.8
			continue
		if m == hero and not hero_ai:
			_hero_step(m, dt)
		elif m.fleeing:
			_flee_step(m, dt)
		else:
			_soldier_step(m, dt)
		if m.mounted:
			_turn_horse(m, dt)
	_prof("men", t0)
	t0 = Time.get_ticks_usec()
	if siege != null:
		siege.step(self, dt)
	_separate()
	if siege != null:
		# no one pushed into a wall; every man at the height he stands
		for m in soldiers:
			if m.gone:
				continue
			if m.free != Vector2.INF and (siege.blocked(m.pos) or not siege.can_step(m.free, m.pos)):
				m.pos = m.free
			else:
				m.free = m.pos
			m.up = siege.up_at(m.pos)
	_prof("separate", t0)
	t0 = Time.get_ticks_usec()
	_arrows_step(dt)
	_prof("arrows", t0)
	t0 = Time.get_ticks_usec()
	if int(time * 30.0) % 90 == 0:
		soldiers = soldiers.filter(func(m: RTSoldier) -> bool: return not m.gone)
	_morale_step(dt)
	_news(dt)
	_look(dt)
	_prof("rest", t0)
	if events.size() > 4000: # nobody is listening (tests): don't let them pile up
		events.clear()
	_check_end()


## Timing the parts of a step (tests/rt_load.gd --profile): the worst of each, in ms.
var profile := {}
var profiling := false


func _prof(part: String, since: int) -> void:
	if profiling:
		profile[part] = maxf(float(profile.get(part, 0.0)), (Time.get_ticks_usec() - since) / 1000.0)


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
			if o.has("places") and o["order"] == "hold":
				# places given one by one (defenders along a wall: SiegeDefence)
				var pl: Array = o["places"]
				for i in men.size():
					men[i].slot = pl[i] if i < pl.size() else (pl[-1] if not pl.is_empty() else men[i].pos)
				continue
			var anchor: Vector2 = o["anchor"]
			if o["order"] == "follow" and hero != null and hero.active() and s == 0:
				anchor = hero.pos - hero.facing * 8.0
			var f: Vector2 = o["facing"]
			# charging from afar: the group advances in its formation, and runs in only when close
			var was_closing: bool = o.get("closing", false)
			o["closing"] = false
			if o["order"] == "charge" or o["order"] == "engage":
				var c := group_info(s, gr)["centre"] as Vector2
				var aim := Vector2.INF
				if o.has("target") and int(group_info(1 - s, o["target"])["men"]) > 0:
					aim = group_info(1 - s, o["target"])["centre"]
				else:
					var ne: Array = nearest_enemy_to(s, c)
					if ne[0] != null:
						aim = (ne[0] as RTSoldier).pos
				var run := float(r["charge_run"]["mounted" if men[0].mounted else "foot"])
				if aim != Vector2.INF and c.distance_to(aim) > run:
					f = (aim - c).normalized()
					o["facing"] = f
					anchor = c + f * 20.0
					o["closing"] = true
				elif was_closing:
					events.append({"kind": "run_in", "pos": group_info(s, gr)["centre"], "mounted": men[0].mounted})
			var places := shape(o["formation"], men.size(), anchor, f, men[0].mounted)
			_assign(men, places, f, o["formation"] == "square")


## Men to places without crossing each other: the foremost men take the front rank, and in
## each rank the leftmost the leftmost place (a square: as numbered).
func _assign(men: Array[RTSoldier], places: Array[Vector2], f: Vector2, as_numbered := false) -> void:
	if as_numbered:
		for i in men.size():
			men[i].slot = places[i]
		return
	var rt := Vector2(-f.y, f.x)
	var order := men.duplicate()
	order.sort_custom(func(a: RTSoldier, b: RTSoldier) -> bool: return a.pos.dot(f) > b.pos.dot(f))
	# ranks: places in a row share their depth (shape lays them out rank by rank, front first)
	var i := 0
	while i < places.size():
		var depth := places[i].dot(f)
		var j := i
		while j < places.size() and absf(places[j].dot(f) - depth) < 0.05:
			j += 1
		var rank_men := order.slice(i, j)
		var rank_places := places.slice(i, j)
		rank_men.sort_custom(func(a: RTSoldier, b: RTSoldier) -> bool: return a.pos.dot(rt) < b.pos.dot(rt))
		rank_places.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.dot(rt) < b.dot(rt))
		for k in rank_men.size():
			(rank_men[k] as RTSoldier).slot = rank_places[k]
		i = j


## Places for n men in a formation around `anchor`, facing `f`: `spacing` apart, but never
## closer than their bodies (body.box, plus body.gap): riders ride knee to knee, a horse's
## length and a little behind the one before.
func shape(form: String, n: int, anchor: Vector2, f: Vector2, mounted := false) -> Array[Vector2]:
	var fr: Dictionary = r["formations"][form]
	var box: Dictionary = r["body"]["horse" if mounted else "foot"]
	var gap := float(r["body"]["gap"])
	var sp := maxf(float(fr["spacing"]), float(box["width"]) + gap) # across
	var deep := maxf(float(fr["spacing"]), float(box["length"]) + gap) # one rank behind another
	var right := Vector2(-f.y, f.x)
	var out: Array[Vector2] = []
	match form:
		"square":
			var per := maxi(1, ceili(n / 4.0))
			sp = maxf(sp, deep) # on a square's sides men face every way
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
					out.append(anchor + f * (-row * deep) + right * ((c - row * 0.5) * sp))
					i += 1
				row += 1
		_:
			var w := mini(int(fr["width"]), n)
			for i in n:
				var col := i % w
				var row := i / w
				out.append(anchor + right * ((col - (w - 1) * 0.5) * sp) - f * (row * deep))
	return out


# --- a man's second ----------------------------------------------------------------

func _soldier_step(m: RTSoldier, dt: float) -> void:
	var o: Dictionary = orders[m.side][m.group]
	m.think_in -= dt
	if m.target != null and not m.target.active():
		# his man is down: he looks again within a moment (not all of them in the same step)
		m.target = null
		m.think_in = minf(m.think_in, rng.randf() * 0.2)
	if m.think_in <= 0.0:
		m.think_in = 0.4
		m.sees = false
		if m.ammo > 0 and m.shot > 0.0 and o["fire"]:
			m.target = _seen_target(m, o.get("target", ""))
			m.sees = m.target != null
		if m.target == null or not m.sees:
			m.target = _nearest_enemy(m, o.get("target", ""))
		m.threat = (_nearest_enemy(m) if o.has("target") else m.target) if o["skirmish"] else null
	var t := m.target
	var dist := m.pos.distance_to(t.pos) if t != null else INF
	var shooter := m.ammo > 0 and m.shot > 0.0
	var want := m.slot
	var attacking: bool = (o["order"] == "charge" or o["order"] == "engage") and not o.get("closing", false)
	if t != null and shooter and o["fire"] and m.sees and dist <= range_of(m, t):
		# skirmishers keep their distance from the nearest enemy; others shoot from where they are
		var th := m.threat if m.threat != null and m.threat.active() else t
		if o["skirmish"] and m.pos.distance_to(th.pos) < m.shot * _skirmish_keep:
			want = m.pos + (m.pos - th.pos).normalized() * 10.0
		elif attacking:
			want = m.pos
		_shoot(m, t)
	elif t != null and (attacking or dist <= m.reach + 3.0 or (not shooter and m.shot > 0.0 and dist < 20.0)):
		want = t.pos
		if dist <= m.reach and absf(m.up - t.up) <= _reach_up:
			want = m.pos
			_strike(m, t)
	_move_toward(m, _route(m, want), dt, o["formation"] == "shieldwall")
	if t != null and dist < 40.0:
		m.facing = (t.pos - m.pos) / maxf(dist, 0.01)
	elif m.vel.length_squared() > 0.25:
		m.facing = m.vel.normalized()


func _hero_step(m: RTSoldier, dt: float) -> void:
	if hero_guard:
		_hero_guard(m)
	var sp := float(r["speed"]["mounted" if m.mounted else "hero"])
	if hero_move != Vector2.ZERO:
		sp *= ground_speed(m, hero_move.normalized())
	m.vel = hero_move.normalized() * sp if hero_move != Vector2.ZERO else Vector2.ZERO
	var hp := (m.pos + m.vel * dt).clamp(Vector2.ZERO, field)
	if siege != null:
		hp = siege.move(m.pos, hp)
	if not (ground.deep(hp) and not ground.deep(m.pos)):
		m.pos = hp
	if hero_aim != m.pos:
		m.facing = (hero_aim - m.pos).normalized()
	if hero_attack and m.cooldown <= 0.0:
		if m.weapon == "ranged" and m.ammo > 0:
			var aim_at := RTSoldier.new()
			aim_at.pos = hero_aim
			_shoot(m, aim_at)
		else:
			# a stroke: it lands on whatever the weapon meets on its way (_stroke_step)
			m.cooldown = float(r["weapons"][m.weapon]["cooldown"])
			swing_at = time
			m.struck_at = time
			m.stroke = {"at": time, "last": -1.0, "done": false}
	if not m.stroke.is_empty() and not m.stroke["done"]:
		_stroke_step(m)


## The hero's weapon on its way (realtime.json weapons.<kind>.stroke): a swing sweeps its
## blade from one side to the other (from, to: degrees off where he faces, + to his right);
## a thrust drives the point straight out. Its edge or point goes from start to end of the
## strike's time (view.sprites.strike seconds, as the figure plays it), reaching
## stroke.tip metres from his middle. The first body it meets stops it: an enemy takes the
## blow (and may still block or turn it: _blow), one of his own just stops it.
func _stroke_step(m: RTSoldier) -> void:
	var st: Dictionary = r["weapons"][m.weapon]["stroke"]
	var u := (time - float(m.stroke["at"])) / float(r["view"]["sprites"]["strike"])
	var u0 := float(st["start"])
	var u1 := float(st["end"])
	if u < u0:
		return
	var q := clampf((u - u0) / (u1 - u0), 0.0, 1.0)
	var last := float(m.stroke["last"])
	var from_q := maxf(last, 0.0)
	# every few degrees (or centimetres) since the last step, so nothing is swept past
	var n := maxi(1, int(ceil((q - from_q) * 12.0)))
	for i in range(0 if last < 0.0 else 1, n + 1):
		var blade := stroke_blade(m, lerpf(from_q, q, float(i) / n))
		var hit := _blade_meets(m, blade[0], blade[1])
		if hit != null:
			m.stroke["done"] = true
			if hit.side != m.side:
				_blow(m, hit)
			return
	m.stroke["last"] = q
	if u >= u1:
		m.stroke["done"] = true


## Where the hero's weapon is at q (0..1 of its stroke): [hand, tip], on the ground.
func stroke_blade(m: RTSoldier, q: float) -> Array:
	var st: Dictionary = r["weapons"][m.weapon]["stroke"]
	var tip := float(st["tip"])
	var hand := float(st["hand"])
	var f := m.facing.normalized() if m.facing.length_squared() > 0.001 else Vector2.RIGHT
	if st["kind"] == "thrust":
		return [m.pos + f * hand, m.pos + f * lerpf(hand + 0.1, tip, q)]
	var a := deg_to_rad(lerpf(float(st["from"]), float(st["to"]), q))
	var d := f.rotated(a)
	return [m.pos + d * hand, m.pos + d * tip]


## The first body (nearest his hand) that the blade from a to b passes through, at a height
## he can reach; null if none.
func _blade_meets(m: RTSoldier, a: Vector2, b: Vector2) -> RTSoldier:
	var best: RTSoldier = null
	var bk := INF
	for e in _near(m.pos, a.distance_to(b) + m.pos.distance_to(a) + 1.5):
		if e == m or not e.alive or e.gone or absf(e.up - m.up) > _reach_up:
			continue
		var k := _box_entry(a, b, e.pos, body_dir(e), half_box(e))
		if k >= 0.0 and k < bk:
			bk = k
			best = e
	return best


## How far the hero's weapon reaches from his middle: its stroke's tip (metres).
func swing_reach(m: RTSoldier) -> float:
	return float(r["weapons"][m.weapon]["stroke"]["tip"])


## The nearest point of a man's body (his box on the ground: a rider's horse) to p.
func _to_body(p: Vector2, e: RTSoldier) -> Vector2:
	var f := body_dir(e)
	if f.length_squared() < 0.001:
		f = Vector2.RIGHT
	f = f.normalized()
	var rt := Vector2(-f.y, f.x)
	var h := half_box(e)
	var d := p - e.pos
	return e.pos + f * clampf(d.dot(f), -h.x, h.x) + rt * clampf(d.dot(rt), -h.y, h.y)


## While the player commands from the battle map: the hero stands where he is, strikes the
## nearest enemy in reach, or (with a bow) shoots the nearest enemy his side sees in range.
func _hero_guard(m: RTSoldier) -> void:
	hero_move = Vector2.ZERO
	hero_attack = false
	var best: RTSoldier = null
	var bd := INF
	if m.weapon == "ranged" and m.ammo > 0:
		for e in _alive[1 - m.side]:
			var d: float = e.pos.distance_to(m.pos)
			if d < bd and d <= range_of(m, e) and knows(m.side, e):
				bd = d
				best = e
	else:
		var reach := swing_reach(m)
		for e in _near(m.pos, reach + 1.5):
			if e.side != m.side and e.active():
				var d := _to_body(m.pos, e).distance_to(m.pos)
				if d <= reach and d < bd:
					bd = d
					best = e
	if best != null:
		hero_aim = best.pos
		hero_attack = true


func _flee_step(m: RTSoldier, dt: float) -> void:
	var edge := Vector2(-20.0 if m.side == 0 else field.x + 20.0, m.pos.y)
	_move_toward(m, _route(m, edge), dt)
	if m.pos.x < 0.0 or m.pos.x > field.x:
		m.gone = true # off the field: alive, and out of the battle


func _move_toward(m: RTSoldier, p: Vector2, dt: float, wall := false) -> void:
	var d := p - m.pos
	var l := d.length()
	if l < 0.1:
		m.vel *= 0.5
		return
	var sp := m.speed * (_sw_speed if wall and not m.fleeing else 1.0) * ground_speed(m, d / l)
	if siege != null:
		sp *= siege.speed_at(m.pos)
	m.vel = m.vel.lerp(d / l * minf(sp, l / maxf(dt, 0.001)), minf(1.0, dt * 6.0))
	var np := m.pos + m.vel * dt
	if ground.river > 0 and ground.deep(np) and not ground.deep(m.pos):
		# deep water: no further; slide along the bank if he can
		var nx := Vector2(np.x, m.pos.y)
		var ny := Vector2(m.pos.x, np.y)
		np = ny if not ground.deep(ny) else (nx if not ground.deep(nx) else m.pos)
		m.vel = (np - m.pos) / maxf(dt, 0.001)
	if siege != null:
		np = siege.move(m.pos, np)
	m.pos = np
	m.pos.y = clampf(m.pos.y, 0.0, field.y)
	if not m.fleeing:
		m.pos.x = clampf(m.pos.x, 0.0, field.x)


func _nearest_enemy(m: RTSoldier, only := "") -> RTSoldier:
	if siege != null and m.shot <= 0.0:
		# in an assault, a man who fights hand to hand goes for one he can reach: the nearest at
		# his own height within LEVEL_LOOK, before one up on a wall or down below it
		var same: RTSoldier = null
		var sd := LEVEL_LOOK * LEVEL_LOOK
		for e in _near(m.pos, LEVEL_LOOK):
			if e.side != m.side and e.active() and absf(e.up - m.up) <= _reach_up:
				var d0: float = e.pos.distance_squared_to(m.pos)
				if d0 < sd:
					sd = d0
					same = e
		if same != null:
			return same
	if only != "":
		var t := _nearest_enemy_in(m, only)
		if t != null:
			return t
	# look through the grid in widening rings first; the whole field only if nobody is near
	var radius := 8.0
	while radius <= 16.0:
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
	for e in _alive[1 - m.side]:
		if e.active():
			var d: float = e.pos.distance_squared_to(m.pos)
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
	var ck := "%d|%s|%d" % [s, gr, viewer]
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
	var fog := viewer >= 0 and viewer != s
	for m in soldiers:
		if m.side == s and m.group == gr and m.active():
			if fog and not knows(viewer, m):
				continue
			men += 1
			var p := (m.atk + m.def) * m.hp / 60.0 * (1.4 if m.mounted else 1.0)
			power += p
			if m.weapon == "ranged":
				ranged += p
				ammo += m.ammo
				ammo_max += int(r["weapons"]["ranged"]["ammo"])
			xs.append(m.pos.x)
			ys.append(m.pos.y)
			if m.target != null and m.target.active() and m.pos.distance_to(m.target.pos) <= m.reach + 1.0:
				engaged += 1
	# the middle man's place, not the average: a fresh wave at the edge doesn't drag the
	# group's centre away from where most of it fights
	var c: Vector2 = orders[s][gr]["anchor"] if gr in orders[s] else Vector2.ZERO
	if men > 0:
		xs.sort()
		ys.sort()
		c = Vector2(xs[men / 2], ys[men / 2])
		if fog:
			_last_seen["%d|%d|%s" % [viewer, s, gr]] = c
	elif fog:
		c = _last_seen.get("%d|%d|%s" % [viewer, s, gr], _home(s, gr))
	return {"men": men, "power": power, "ranged": ranged, "centre": c, "engaged": engaged,
		"ammo": float(ammo) / ammo_max if ammo_max > 0 else 0.0}


## The nearest enemy man to a point, and how far.
func nearest_enemy_to(s: int, p: Vector2) -> Array:
	var radius := 16.0
	while radius <= 16.0:
		var b: RTSoldier = null
		var d2 := INF
		for e in _near(p, radius):
			if e.side != s and e.active() and (viewer != s or knows(s, e)):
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
		if e.side != s and e.active() and (viewer != s or knows(s, e)):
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


# --- the ground --------------------------------------------------------------------

## How fast a man goes, as a share of his speed, heading `dir` from where he stands: slower
## up a slope, a little faster down it, slow in woods (riders most) and marsh.
func ground_speed(m: RTSoldier, dir: Vector2) -> float:
	var k := 1.0
	var s := ground.slope(m.pos, m.pos + dir * 10.0)
	if s > 0.0:
		k = maxf(0.25, 1.0 - float(_g["up_riders" if m.mounted else "up_foot"]) * s)
	else:
		k = minf(float(_g["down_max"]), 1.0 - float(_g["down"]) * s)
	var i := ground._idx(m.pos)
	if ground.trees[i] == 1:
		k *= float(_g["woods_riders" if m.mounted else "woods_foot"])
	if ground.marsh[i] == 1:
		k *= float(_g["marsh"])
	if ground.river > 0 and ground.water[i] == 2:
		k *= _ford
	return k


## Where a man heading for `want` goes now: across the river, by a ford.
func _route(m: RTSoldier, want: Vector2) -> Vector2:
	if siege != null:
		want = siege.route(self, m, want)
	if ground.river > 0 and ground.crosses(m.pos, want):
		if ground.at_ford(m.pos):
			# in the ford: straight across to the far bank, then on
			var far := signf(want.x - ground.river_at(m.pos.y))
			return Vector2(ground.river_at(m.pos.y) + far * (ground.river_width * 0.5 + 15.0), m.pos.y)
		return ground.ford_between(m.pos, want)
	return want


## How far a man's bow carries against a man: further from higher ground.
func range_of(m: RTSoldier, t: RTSoldier) -> float:
	var dh := ground.height_at(m.pos) + m.up - ground.height_at(t.pos) - t.up
	return maxf(m.shot * float(_g["min_range"]), m.shot + float(_g["range_per_metre"]) * dh)


## Whether a man sees another: the ground and the woods between them (BattleTerrain.sees).
func can_see(m: RTSoldier, t: RTSoldier) -> bool:
	var ea := float(_g["eye_riders" if m.mounted else "eye_foot"]) + m.up
	var eb := float(_g["eye_riders" if t.mounted else "eye_foot"]) + t.up
	if not ground.sees(m.pos, t.pos, ea, eb):
		return false
	# walls and buildings between them, if this is an assault
	return siege == null or not siege.cuts_line(m.pos, ea, t.pos, eb)


## A shooter's mark: the nearest enemy (of group `only`, if it has any men) he can see and
## reach, looking at the few nearest; null if none.
func _seen_target(m: RTSoldier, only := "") -> RTSoldier:
	# the six nearest in reach, kept in order by insertion
	var near: Array = []
	var far := m.shot + float(_g["range_per_metre"]) * 40.0
	var f2 := far * far
	for e in _alive[1 - m.side]:
		if e.active() and (only == "" or e.group == only):
			var d: float = e.pos.distance_squared_to(m.pos)
			if d > f2 or (near.size() >= 6 and d >= float(near[-1][0])):
				continue
			var i := near.size()
			while i > 0 and float(near[i - 1][0]) > d:
				i -= 1
			near.insert(i, [d, e])
			if near.size() > 6:
				near.pop_back()
	if near.is_empty() and only != "":
		return _seen_target(m, "")
	var hold := float(r["weapons"]["ranged"]["hold_near"])
	for i in near.size():
		var e: RTSoldier = near[i][1]
		if sqrt(float(near[i][0])) <= range_of(m, e) and can_see(m, e) and not _in_press(e, m.side, hold):
			return e
	return null


## Whether one of side s's men stands within `within` metres of a man (archers hold their shot).
func _in_press(e: RTSoldier, s: int, within: float) -> bool:
	for o in _near(e.pos, within):
		if o.side == s and o.active() and o.pos.distance_to(e.pos) <= within:
			return true
	return false


# --- blows and arrows --------------------------------------------------------------

func _strike(m: RTSoldier, t: RTSoldier) -> void:
	if m.cooldown > 0.0:
		return
	m.cooldown = float(r["weapons"][m.weapon]["cooldown"]) * rng.randf_range(0.85, 1.15)
	_blow(m, t)


func _blow(m: RTSoldier, t: RTSoldier) -> void:
	m.struck_at = time
	last_struck = t
	var from := _quarter(t, m.pos)
	var def := _def_of(t, m.mounted, from)
	var bm := float(_g["blow_max"])
	var up := clampf(1.0 + float(_g["blow_per_metre"]) * (ground.height_at(m.pos) - ground.height_at(t.pos)), 1.0 - bm, 1.0 + bm)
	var hit := clampf(m.atk * up / (m.atk * up + def), float(r["hit"]["min"]), float(r["hit"]["max"]))
	if rng.randf() > hit:
		if t.shield:
			t.blocked_at = time
		events.append({"kind": "block" if t.shield else "hit", "pos": t.pos})
		return
	events.append({"kind": "hit", "pos": t.pos})
	var wr: Dictionary = r["weapons"][m.weapon]
	var k := float(wr["damage"])
	if m.mounted and m.vel.length() >= float(r["charge"]["min_speed"]):
		k *= float(r["charge"]["bonus"])
		if not t.mounted and t.weapon != "polearm" and t != hero:
			events.append({"kind": "charge", "pos": t.pos})
			# thrown back by the horse, and reeling
			t.pos += m.vel.normalized() * float(r["charge"]["knock"])
			t.stun = float(r["charge"]["stun"])
		if _form_of(m) == "wedge":
			k *= float(r["formations"]["wedge"]["charge"])
	if m.weapon == "polearm" and t.mounted:
		k *= float(wr["vs_riders"])
	if t.mounted and rng.randf() < _at_horse(m):
		# the blow falls on his horse: no shield, the horse's own hide (body.horse.def)
		var hd := float(r["body"]["horse"]["def"])
		var hit_h := clampf(m.atk * up / (m.atk * up + hd), float(r["hit"]["min"]), float(r["hit"]["max"]))
		if rng.randf() <= hit_h:
			_hurt_horse(t, m.atk * up * float(r["damage"]["per_atk"]) * k * _armour(hd) * rng.randf_range(0.7, 1.3), m.group, "blade")
		return
	_hurt(t, m.atk * up * float(r["damage"]["per_atk"]) * k * _armour(def) * rng.randf_range(0.7, 1.3), m.group, "blade", from)


## How often a blow at a rider falls on his horse (body.horse.blows_at): spearmen go for the
## horse, other men on foot less, riders least.
func _at_horse(m: RTSoldier) -> float:
	var ba: Dictionary = r["body"]["horse"]["blows_at"]
	if m.mounted:
		return float(ba["rider"])
	return float(ba["polearm" if m.weapon == "polearm" else "foot"])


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
	elif t.shield and form == "shieldwall" and t.vel.length() < 1.0:
		d += float(r["formations"]["shieldwall"]["def_bonus"])
	if against_rider and form == "square":
		d += float(r["formations"]["square"]["vs_riders"])
	return d


func _form_of(t: RTSoldier) -> String:
	return orders[t.side][t.group]["formation"] if t.group in orders[t.side] else ""


func _armour(def: float) -> float:
	var ak := float(r["damage"]["armour_k"])
	return ak / (ak + def)


## An archer looses at a man (or, the hero, at a point on the ground: a bare RTSoldier there):
## the angle that would bring the arrow down on him where he will be, the aim a little off.
func _shoot(m: RTSoldier, t: RTSoldier) -> void:
	var wr: Dictionary = r["weapons"]["ranged"]
	if m.cooldown > 0.0 or m.ammo <= 0:
		return
	m.cooldown = float(wr["reload"]) * rng.randf_range(0.85, 1.15)
	m.ammo -= 1
	m.shot_at = time
	events.append({"kind": "shot", "pos": m.pos})
	var v0 := float(wr["arrow_speed"])
	var g := float(wr["gravity"])
	var z0 := ground.height_at(m.pos) + m.up + float(wr["release"]["mounted" if m.mounted else "foot"])
	# where he will be when it comes down (flight time from the straight distance, once refined)
	var mark := t.pos
	for i in 2:
		var tof := m.pos.distance_to(mark) / (v0 * 0.95)
		mark = t.pos + t.vel * tof
	var d := maxf(1.0, m.pos.distance_to(mark))
	var dz := ground.height_at(mark) + t.up + 1.0 - z0 # at his chest
	var under := v0 * v0 * v0 * v0 - g * (g * d * d + 2.0 * dz * v0 * v0)
	var angle := atan((v0 * v0 - sqrt(under)) / (g * d)) if under >= 0.0 else PI / 4.0
	# the archer's hand: worse for a poor one, better for a good one
	var err: Dictionary = wr["aim_error"]
	var skill := clampf(1.3 - 0.06 * m.atk, 0.6, 1.3)
	angle += deg_to_rad(rng.randfn(0.0, float(err["elevation"]) * skill))
	var dir := (mark - m.pos).normalized().rotated(deg_to_rad(rng.randfn(0.0, float(err["azimuth"]) * skill)))
	var sp := v0 * (1.0 + rng.randfn(0.0, float(err["draw"]) * skill))
	var vel := Vector3(dir.x * cos(angle) * sp, dir.y * cos(angle) * sp, sin(angle) * sp)
	arrows.append({"pos": Vector3(m.pos.x, m.pos.y, z0), "vel": vel, "side": m.side, "shooter": m, "cell": ground._idx(m.pos),
		"dmg": m.atk * float(r["damage"]["per_atk"]) * float(wr["arrow_damage"]), "by": m.group})


## Arrows in flight: gravity, then whom each strikes this step (the first body its path
## crosses: a cylinder on the ground), the trees, the ground.
func _arrows_step(dt: float) -> void:
	var g := float(r["weapons"]["ranged"]["gravity"])
	var body: Dictionary = r["body"]
	var canopy := float(r["fields"]["canopy"])
	for side in 2:
		under_fire[side] *= pow(0.7, dt) # fades over a few seconds
	for a in arrows.duplicate():
		var v: Vector3 = a["vel"]
		var p0: Vector3 = a["pos"]
		v.z -= g * dt
		var p := p0 + v * dt
		a["vel"] = v
		a["pos"] = p
		var f0 := Vector2(p0.x, p0.y)
		var f1 := Vector2(p.x, p.y)
		if f1.x < 0.0 or f1.y < 0.0 or f1.x > field.x or f1.y > field.y:
			arrows.erase(a)
			continue
		# trees: below the canopy, each wooded cell it enters may stop it
		var ci := ground._idx(f1)
		if ci != int(a["cell"]):
			a["cell"] = ci
			if ground.trees[ci] == 1 and p.z < ground.height_at(f1) + canopy and rng.randf() < _tree_stop:
				arrows.erase(a)
				continue
		# the first body on its path this step
		var struck: RTSoldier = null
		var struck_horse := false
		var first := INF
		var step := f0.distance_to(f1)
		for e in _near((f0 + f1) * 0.5, step * 0.5 + 1.4):
			if not e.alive or e.gone or e == a["shooter"]:
				continue
			var foot: float = ground.height_at(e.pos) + e.up
			# the man: a cylinder, standing, or sitting his horse
			var bd: Dictionary = body["rider" if e.mounted else "foot"]
			var q := Geometry2D.get_closest_point_to_segment(e.pos, f0, f1)
			if q.distance_to(e.pos) <= float(bd["radius"]):
				var k := q.distance_to(f0) / maxf(step, 0.001)
				var z := lerpf(p0.z, p.z, k)
				if z >= foot + float(bd.get("from", 0.0)) and z <= foot + float(bd["height"]) and k < first:
					first = k
					struck = e
					struck_horse = false
			if e.mounted:
				# his horse: a box turned his way, from the ground to body.horse.height
				var kh := _box_entry(f0, f1, e.pos, e.heading, half_box(e))
				if kh >= 0.0 and kh < first:
					var zh := lerpf(p0.z, p.z, kh)
					if zh >= foot and zh <= foot + float(body["horse"]["height"]):
						first = kh
						struck = e
						struck_horse = true
		# a wall or a building in its way
		if siege != null and siege.stops_arrow(f1, p.z - ground.height_at(f1)):
			arrows.erase(a)
			continue
		if struck != null and struck_horse:
			under_fire[struck.side] += 1.0
			_hurt_horse(struck, float(a["dmg"]) * _armour(float(body["horse"]["def"])) * rng.randf_range(0.7, 1.3), a["by"], "arrow")
			arrows.erase(a)
			continue
		if struck != null:
			var e := struck
			# a man up on a wall: the parapet takes some
			if siege != null and e.up > 0.0 and rng.randf() < siege.cover_at(e.pos) and p0.z < ground.height_at(e.pos) + e.up + 1.6:
				arrows.erase(a)
				continue
			var from := _quarter(e, f0 - Vector2(v.x, v.y))
			var block := 0.0
			if e.shield and from != "rear":
				block = float(r["shield_block"]["wall" if from == "front" and _form_of(e) == "shieldwall" and e.vel.length() < 1.0 else "front"])
				if from == "flank":
					block *= 0.5
			under_fire[e.side] += 1.0
			if rng.randf() >= block:
				var own := e.side == int(a["side"])
				_hurt(e, float(a["dmg"]) * _armour(_def_of(e, false, from)) * rng.randf_range(0.7, 1.3), a["by"], "arrow, own side" if own else "arrow", from)
			arrows.erase(a)
			continue
		# into the ground
		var floor := ground.height_at(f1)
		if p.z <= floor:
			landed.append(Vector3(f1.x, f1.y, atan2(v.y, v.x)))
			if landed.size() > 3000:
				landed.pop_front()
			arrows.erase(a)


## Where along f0→f1 (0..1) the segment enters a box centred at c, turned to f, half sizes
## h (length, width); -1 if it misses. 0 if it starts inside.
static func _box_entry(f0: Vector2, f1: Vector2, c: Vector2, f: Vector2, h: Vector2) -> float:
	if f.length_squared() < 0.001:
		f = Vector2.RIGHT
	f = f.normalized()
	var rt := Vector2(-f.y, f.x)
	var a := Vector2((f0 - c).dot(f), (f0 - c).dot(rt))
	var d := Vector2((f1 - f0).dot(f), (f1 - f0).dot(rt))
	var t0 := 0.0
	var t1 := 1.0
	for i in 2:
		if absf(d[i]) < 0.000001:
			if absf(a[i]) > h[i]:
				return -1.0
			continue
		var ta := (-h[i] - a[i]) / d[i]
		var tb := (h[i] - a[i]) / d[i]
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
		if t0 > t1:
			return -1.0
	return t0


## A wound to a rider's horse. Killed, it falls; he is thrown, and fights on foot.
func _hurt_horse(t: RTSoldier, dmg: float, by := "", how := "") -> void:
	t.horse_hp -= dmg
	t.hit_at = time
	if t.horse_hp > 0.0 or not t.mounted:
		return
	t.mounted = false
	t.horse_hp = 0.0
	t.stun = float(r["body"]["horse"]["thrown"])
	_fit_out(t)
	horses_lost[t.side] += 1
	events.append({"kind": "horse_fall", "pos": t.pos, "side": t.side, "man": t, "facing": t.heading})
	if t == hero:
		log.append("Your horse is killed under you! You fight on foot.")
	if by != "":
		var k := "%d %s>%s %s" % [1 - t.side, by, t.group, "horse, " + how]
		kills[k] = int(kills.get(k, 0)) + 1


func _hurt(t: RTSoldier, dmg: float, by := "", how := "", from := "front") -> void:
	t.hp -= dmg
	t.hit_at = time
	if t.hp <= 0.0 and t.alive:
		_fall(t, from)
		if by != "":
			var k := "%d %s>%s %s %s" % [t.side if how.ends_with("own side") else 1 - t.side, by, t.group, how, from]
			kills[k] = int(kills.get(k, 0)) + 1


## A man falls: taken from his group at once, dead or only wounded.
func _fall(t: RTSoldier, from := "front") -> void:
	t.alive = false
	t.gone = true
	events.append({"kind": "fall", "pos": t.pos, "side": t.side, "man": t})
	if t == hero:
		log.append("You are struck down! Your men fight on without you.")
		morale[0] -= float(r["rally"]["fallen"])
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


# --- sight ---------------------------------------------------------------------------

## Twice a second: which enemy men each side's men see (RTSoldier.seen_by). Each enemy is
## looked at from the few of that side's men nearest him (and, for the player, his hero).
var _look_tick := 0.0
var _look_side := 1


func _look(dt: float) -> void:
	_look_tick -= dt
	if _look_tick > 0.0:
		return
	_look_tick = 0.25
	_look_side = 1 - _look_side # one side looks at a time: each every half second
	var sr: Dictionary = r["sight"]
	var reach := float(sr["range"])
	var k := int(sr["observers"])
	var eye_foot := float(_g["eye_foot"])
	var eye_riders := float(_g["eye_riders"])
	for v in [_look_side]: # the side looking
		var mine: Array[RTSoldier] = []
		for m in soldiers:
			if m.side == v and m.active():
				mine.append(m)
		for e in soldiers:
			if e.side == v or not e.active():
				continue
			if e.target != null and e.target.side == v and e.pos.distance_to(e.target.pos) < 5.0:
				e.seen_by[v] = time # fighting one of ours: seen
				continue
			# the few nearest of the side's men (kept in order by insertion)
			var best: Array = []
			var r2 := reach * reach
			for m in mine:
				var d := m.pos.distance_squared_to(e.pos)
				if d > r2 or (best.size() >= k and d >= float(best[-1][0])):
					continue
				var i := best.size()
				while i > 0 and float(best[i - 1][0]) > d:
					i -= 1
				best.insert(i, [d, m])
				if best.size() > k:
					best.pop_back()
			if v == 0 and hero != null and hero.active() and hero.pos.distance_to(e.pos) < reach:
				best.append([0.0, hero])
			for b in best:
				var m: RTSoldier = b[1]
				if (siege == null and ground.sees(m.pos, e.pos, eye_riders if m.mounted else eye_foot, eye_riders if e.mounted else eye_foot)) or (siege != null and can_see(m, e)):
					e.seen_by[v] = time
					break


## Whether side v knows where a man is: one of its own, or seen by its men a moment ago.
func knows(v: int, e: RTSoldier) -> bool:
	return e.side == v or time - float(e.seen_by[v]) <= _memory


## Whether the player sees an enemy man now (or saw him a moment ago).
func seen(e: RTSoldier) -> bool:
	return knows(0, e)


# --- news ----------------------------------------------------------------------------

## Once a second: what's worth telling the player (a group broken, archers out of arrows).
var _news_tick := 0.0
var _seen := {} # "side|group" -> {men, ammo} at the last look


func _news(dt: float) -> void:
	_news_tick += dt
	if _news_tick < 1.0:
		return
	_news_tick = 0.0
	const NAMES := {"infantry": "infantry", "cavalry": "riders", "missile": "archers", "missile_cavalry": "horse archers"}
	for s in 2:
		for gr in GROUPS:
			var gi := group_info(s, gr)
			var k := "%d|%s" % [s, gr]
			var was: Dictionary = _seen.get(k, {"men": 0, "ammo": 1.0, "most": 0})
			var most := maxi(int(was["most"]), int(gi["men"]))
			var whose := "Your" if s == 0 else "Their"
			if int(was["men"]) >= 5 and int(gi["men"]) == 0:
				log.append("%s %s are broken." % [whose, NAMES[gr]])
			elif most >= 10 and int(was["men"]) > most / 2 and int(gi["men"]) <= most / 2:
				log.append("%s %s are down to half." % [whose, NAMES[gr]])
			if gr in ["missile", "missile_cavalry"] and float(was["ammo"]) > 0.05 and float(gi["ammo"]) <= 0.05 and int(gi["men"]) > 0:
				log.append("%s %s are out of arrows." % [whose, NAMES[gr]])
			_seen[k] = {"men": gi["men"], "ammo": gi["ammo"], "most": most}
		if morale[s] < float(r["morale"]["rout_at"]) and not _seen.has("rout%d" % s):
			_seen["rout%d" % s] = true
			log.append("Your men waver!" if s == 0 else "They waver!")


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
	elif time > float(r["time_limit"]):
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


## The hero rallies his men: spirits up, the runners near him turn back. False if he can't yet.
var rally_at := -1000.0


func rally() -> bool:
	var rr: Dictionary = r["rally"]
	if hero == null or not hero.active() or time - rally_at < float(rr["cooldown"]):
		return false
	rally_at = time
	morale[0] = minf(100.0, morale[0] + float(rr["morale"]))
	var back := 0
	for m in soldiers:
		if m.side == 0 and m.fleeing and not m.gone and m.alive and m.pos.distance_to(hero.pos) < float(rr["radius"]):
			m.fleeing = false
			back += 1
	log.append("You rally your men!" + (" %d turn back." % back if back > 0 else ""))
	events.append({"kind": "run_in", "pos": hero.pos, "mounted": false})
	return true


## The player calls the retreat: his men leave the field, the enemy holds it.
func retreat() -> void:
	finish(1, 0, true)


# --- neighbours --------------------------------------------------------------------

const CELL := 3.0


func _rehash() -> void:
	_hash.clear()
	_alive = [[], []]
	for m in soldiers:
		if m.gone:
			continue
		if m.active():
			_alive[m.side].append(m)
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


## How far, and which way, box a (centre d from b's, facing fa, half length and width ha)
## must move to leave box b; zero when they don't overlap (separating axes).
static func _box_push(d: Vector2, fa: Vector2, ha: Vector2, fb: Vector2, hb: Vector2) -> Vector2:
	if fa.length_squared() < 0.001:
		fa = Vector2.RIGHT
	if fb.length_squared() < 0.001:
		fb = Vector2.RIGHT
	fa = fa.normalized()
	fb = fb.normalized()
	var ra := Vector2(-fa.y, fa.x)
	var rb := Vector2(-fb.y, fb.x)
	var best := INF
	var out := Vector2.ZERO
	for u: Vector2 in [fa, ra, fb, rb]:
		var pa := ha.x * absf(fa.dot(u)) + ha.y * absf(ra.dot(u))
		var pb := hb.x * absf(fb.dot(u)) + hb.y * absf(rb.dot(u))
		var dist := d.dot(u)
		var over := pa + pb - absf(dist)
		if over <= 0.0:
			return Vector2.ZERO
		if over < best:
			best = over
			out = u * (over if dist >= 0.0 else -over)
	if d.length_squared() < 0.000001: # one on top of the other: any way out
		return fa * best
	return out


## Men don't stand inside each other: each is a box turned his way (body.foot or
## body.mounted: length along his facing, width across), and boxes that overlap (pairs in the
## same or neighbouring cells) are pushed apart the shortest way out.
func _separate() -> void:
	for pass_i in int(r["body"]["passes"]):
		_separate_once()


## One pass: a horse is heavier than a man (body.horse.weight men), and gives way less.
func _separate_once() -> void:
	var bf: Dictionary = r["body"]["foot"]
	var bm: Dictionary = r["body"]["horse"]
	var half_foot := Vector2(float(bf["length"]), float(bf["width"])) * 0.5
	var half_horse := Vector2(float(bm["length"]), float(bm["width"])) * 0.5
	var heavy := float(bm["weight"])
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
						var ha: Vector2 = half_horse if m.mounted else half_foot
						var hb: Vector2 = half_horse if o.mounted else half_foot
						var d: Vector2 = m.pos - o.pos
						var reach := ha.length() + hb.length()
						if d.length_squared() >= reach * reach:
							continue
						var push := _box_push(d, body_dir(m), ha, body_dir(o), hb)
						if push == Vector2.ZERO:
							continue
						var wm := heavy if m.mounted else 1.0
						var wo := heavy if o.mounted else 1.0
						m.pos += push * (wo / (wm + wo))
						o.pos -= push * (wm / (wm + wo))
						# bumping stops him going that way: no speed left into the other
						var n := push.normalized()
						m.vel -= n * minf(0.0, m.vel.dot(n))
						o.vel -= n * maxf(0.0, o.vel.dot(n))

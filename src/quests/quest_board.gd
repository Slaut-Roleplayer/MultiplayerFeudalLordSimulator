class_name QuestBoard
extends RefCounted
## The quests on offer in every tavern, and the player's quests.
##
## Every quest kind is a script in src/quests/scripts/ (see Quest); new ones are picked up
## from the folder. A tavern's offers are drawn when the player first looks, and again every
## refresh_days.

const SCRIPTS := "res://src/quests/scripts/"

var ctx: QuestContext
var kinds := {} # kind -> script
var offers := {} # settlement id -> {"day": int, "quests": Array[Quest]}
var active: Array[Quest] = []
var _last_hour := -1


func setup(p_ctx: QuestContext) -> void:
	ctx = p_ctx
	for f in DirAccess.get_files_at(SCRIPTS):
		f = f.trim_suffix(".remap") # exported games list compiled scripts this way
		if f.ends_with(".gd"):
			kinds[f.get_basename()] = load(SCRIPTS + f)


## What this settlement's tavern offers today.
func offers_at(settlement_id: int) -> Array[Quest]:
	var day := int(ctx.hours() / 24.0)
	var r := QuestLib.rules()
	var o: Dictionary = offers.get(settlement_id, {})
	if o.is_empty() or day - int(o["day"]) >= int(r["refresh_days"]):
		var m := ctx.sim.market_of(settlement_id)
		var list: Array[Quest] = []
		var names := kinds.keys()
		Gender.shuffle(names, ctx.rng)
		var want := ctx.rng.randi_range(int(r["offers_per_tavern"][0]), int(r["offers_per_tavern"][1]))
		# kinds in a random order, until there are enough offers (most kinds fit only some places)
		for kind: String in names:
			if list.size() >= want:
				break
			var q: Quest = kinds[kind].offer(ctx, m)
			if q != null:
				q.kind = kind
				q.from_id = settlement_id
				list.append(q)
		o = {"day": day, "quests": list}
		offers[settlement_id] = o
	var out: Array[Quest] = []
	for q in o["quests"]:
		if q.state == "offered":
			out.append(q)
	return out


func accept(q: Quest) -> void:
	q.state = "active"
	active.append(q)
	q.on_accept(ctx)
	ctx.tell("You took on: %s." % q.title)


func abandon(q: Quest) -> void:
	q.on_abandon(ctx)
	active.erase(q)


## Call as game time passes: each active quest gets its hours, and late ones fail.
func advance() -> void:
	var h := int(ctx.hours())
	if h == _last_hour:
		return
	_last_hour = h
	for q in active.duplicate():
		if q.state == "active":
			q.on_hour(ctx)
		if q.state == "active" and ctx.hours() > q.deadline:
			q.on_late(ctx)
	_tidy()


## Runs every active quest's hour now (tests).
func advance_now() -> void:
	_last_hour = -1
	advance()


func arrived(settlement_id: int) -> void:
	for q in active.duplicate():
		if q.state == "active":
			q.on_arrive(ctx, settlement_id)
	_tidy()


## The player fought a battle.
func battle(foe: Group, report: Dictionary) -> void:
	for q in active.duplicate():
		if q.state == "active":
			q.on_battle(ctx, foe, report)
	_tidy()


func tidy() -> void:
	_tidy()


func _tidy() -> void:
	for q in active.duplicate():
		if q.state != "active":
			active.erase(q)

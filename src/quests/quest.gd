class_name Quest
extends RefCounted
## One quest. Each kind of quest is its own script in src/quests/scripts/, extending this
## class; QuestBoard finds them there. A script provides:
##   static func offer(ctx: QuestContext, at: Market) -> Quest   (null if it has nothing here)
## and overrides what it needs of the hooks below. Everything quests share is in QuestLib.

var kind := "" # the script's file name
var title := ""
var text := "" # what the giver says
var giver: Hero # who offers it (and pays)
var from_id := 0 # settlement where it was offered
var to_id := 0 # settlement where it ends, if any
var reward := 0.0 # silver
var deadline := INF # game hour by which it must be done
var state := "offered" # offered, active, done, failed
var data := {} # whatever else the script keeps


## The player took it.
func on_accept(_ctx: QuestContext) -> void:
	pass


## Every game hour while active.
func on_hour(_ctx: QuestContext) -> void:
	pass


## The player's band reached a settlement while this is active.
func on_arrive(_ctx: QuestContext, _settlement_id: int) -> void:
	pass


## The player fought `foe` (RTSim or tactical report: winner 0 is the player; "destroyed"
## lists the groups wiped out).
func on_battle(_ctx: QuestContext, _foe: Group, _report: Dictionary) -> void:
	pass


## The deadline passed.
func on_late(ctx: QuestContext) -> void:
	fail(ctx, "Too late: %s." % title)


## The player gave it up.
func on_abandon(ctx: QuestContext) -> void:
	fail(ctx, "You gave up: %s." % title)


## Things the player can do about this quest right now, shown as buttons in the quest log:
## [{"label": String, "ok": bool, "do": Callable}].
func actions(_ctx: QuestContext) -> Array:
	return []


## One line for the quest log: where it stands.
func status(ctx: QuestContext) -> String:
	return "%s — %s" % [title, QuestLib.time_left(ctx, deadline)]


func succeed(ctx: QuestContext, line: String) -> void:
	state = "done"
	ctx.tell(line)


func fail(ctx: QuestContext, line: String) -> void:
	state = "failed"
	ctx.tell(line)

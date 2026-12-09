# Quests

At a settlement, the tavern button (named after the local custom: the mead hall of the Torc,
the tea house of the Tianxia...) shows the quests on offer there, and your own. "Quests" in
the top bar shows your quests anywhere. `--tavern=ID` opens a tavern from the command line.

## Where things are

- `src/quests/scripts/` — **one script per kind of quest**. The board picks up every script
  in this folder; adding a quest is adding a file.
- `src/quests/quest.gd` — `Quest`, the class every quest script extends: its fields (title,
  text, giver, from, to, reward, deadline, state, data) and hooks (`on_accept`, `on_hour`,
  `on_arrive`, `on_late`, `on_abandon`, `status`).
- `src/quests/quest_lib.gd` — `QuestLib`, what every quest can use: a settlement at a
  distance by road, distance in hexes, reward and deadline by distance, new characters,
  paying and judging (relation with the giver, honor with his people), being near a place.
- `src/quests/quest_board.gd` — `QuestBoard`: the offers in each tavern (1-3, drawn anew
  every 7 days) and the player's active quests, moved on every game hour and on arrival.
- `src/quests/quest_context.gd` — `QuestContext`: what a quest can reach (the world, the
  player, his band, telling him things).
- `data/quests/quests.json` — shared numbers, and each quest's own under its id.

## Writing a quest

```gdscript
extends Quest

static func offer(ctx: QuestContext, at: Market) -> Quest:
	# return null if there is nothing to offer here; otherwise a new quest of this script
	# with title, text, giver, to_id, reward and data filled in

func on_accept(ctx: QuestContext) -> void:   # e.g. set the deadline
func on_hour(ctx: QuestContext) -> void:     # every game hour
func on_arrive(ctx: QuestContext, settlement_id: int) -> void:
func on_late(ctx: QuestContext) -> void:     # default: fail
func actions(ctx: QuestContext) -> Array:    # buttons in the quest log: [{label, ok, do}]
```

Call `succeed(ctx, line)` or `fail(ctx, line)` to end it.

## Rewards and deadlines

Reward: 20 + 6 silver per hex of road. Deadline: the time your band would take, twice over,
plus two days.

## The quests so far

- **Escort a merchant's son** (`escort_son`): a merchant wants his son taken to a settlement
  8-40 hexes away. Paid on arrival; his father's regard +10 and honor +2 with his people.
  Late or abandoned: regard −15, honor −3.
- **Guard a caravan** (`join_caravan`): a caravan master in town about to leave hires you to
  ride with his caravan to its next stop. Be within 2 hexes of the destination when it gets
  there: paid 80% of the distance reward. Fails if the caravan is destroyed, goes elsewhere,
  or arrives without you.
- **A slaver's order** (`slaver`): a slaver in a town has a client who wants 3-8 people of a
  given people (one living within 60 hexes): women if his clan holds women as property, men
  if it holds men, either among equals. Within 30 days, at 1.6 × the going price a head.
  However you get them is your business: slaves or prisoners, bought, taken or carried off.
  In his town, "Hand over" in the quest log gives them up and pays.

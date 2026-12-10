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
  paying and judging (relation with the giver, trustworthiness with his people), being near a place.
- `src/quests/quest_board.gd` — `QuestBoard`: the offers in each tavern (1-3, of kinds tried in a random order until there are enough; drawn anew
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
func on_battle(ctx: QuestContext, foe: Group, report: Dictionary) -> void:  # the player fought foe
func on_late(ctx: QuestContext) -> void:     # default: fail
func actions(ctx: QuestContext) -> Array:    # buttons in the quest log: [{label, ok, do}]
```

Call `succeed(ctx, line)` or `fail(ctx, line)` to end it.

## Rewards and deadlines

Reward: 20 + 6 silver per hex of road. Deadline: the time your band would take, twice over,
plus two days.

## The quests so far

- **Escort a merchant's son** (`escort_son`): a merchant wants his son taken to a settlement
  8-40 hexes away. Paid on arrival; his father's regard +10 and trustworthiness +2 with his people.
  Late or abandoned: regard −15, trustworthiness −3.
- **Guard a caravan** (`join_caravan`): a caravan master in town about to leave hires you to
  ride with his caravan to its next stop. Be within 2 hexes of the destination when it gets
  there: paid 80% of the distance reward. Fails if the caravan is destroyed, goes elsewhere,
  or arrives without you.
- **A slaver's order** (`slaver`): a slaver in a town has a client who wants 3-8 people of a
  given people (one living within 60 hexes): women if his clan holds women as property, men
  if it holds men, either among equals. Within 30 days, at 1.6 × the going price a head.
  However you get them is your business: slaves or prisoners, bought, taken or carried off.
  In his town, "Hand over" in the quest log gives them up and pays.
- **A bounty** (`bounty`): a headman puts silver on the bandit band with its lair nearest his
  settlement (within 15 hexes): 40 + 12 a man. Break it (win a battle that leaves it under a
  quarter of its men, the rest scatter; or wipe it out), then collect back in his settlement,
  within 20 days. If someone else breaks it first, no bounty.
- **Fetch goods** (`fetch_goods`): a merchant wants a good that is dear in his market (at
  least 1.4 × its base price), 150-600 silver's worth, within 20 days, however you come by it.
  "Hand over" in his town; he pays 1.25 × his price when he asked, and the goods go into his
  market.
- **A message for a lord** (`message`): someone in a town or fort has a sealed message for a
  lord whose army is on the map 8-45 hexes away. Half the pay on taking it, the rest from the
  lord when you come within a hex of his army. He moves; you hear where he was last seen only
  when you reach a settlement. Late or given up: the sender's regard −12, trustworthiness −4.
- **Bring back the taken** (`rescue`), in four forms, each only where the world allows it:
  - bandits carried off 3-8 of a settlement's people: beat the band, take the captives from
    the spoils screen, bring them home ("Bring home" there): 25 silver a head, paid as they
    come back;
  - a lord's army enslaved the settlement and holds its people: the same against his army,
    50 a head;
  - bandits hold the giver's son or daughter: beat the band, bring the child home: 120 silver;
  - the family pays a ransom (100-300 silver, given to you to carry): find the band, "Pay the
    ransom" when you are on it, bring the child home: 120 silver for you. Fight for the child
    instead and you give the unused ransom back at the end. Keep the family's silver (give up,
    or be too late, while carrying it): their regard −40 and trustworthiness −15.
  25 days.
- **Men for the garrison** (`garrison_men`): the lord of a town or fort wants 5-15 men of a
  type (fighters, spearmen or archers; mounted one time in four) of at least trained or
  seasoned rank, any people, within 30 days: 25/45/70/110/170 silver a man by the rank asked
  (twice for riders). "Hand over" there; they join the garrison.
- **Settlers** (`settlers`): in a town, families led by the giver want to found a village
  (where `Population.site_for` picks) and won't go without an escort. They set off when you
  take the job and march only while you are within 2 hexes of them; bandits may fall on them.
  When they arrive, the village is founded, named after their leader ("Amat-Ishtar's
  steading"), and you are paid (1.6 × the distance reward). Wiped out on the way: failed.

Trustworthiness (docs/reputation.md) is how far a people knows you keep your word: a job
done for one of them raises it a little, a job given up or failed after taking money for it
lowers it.

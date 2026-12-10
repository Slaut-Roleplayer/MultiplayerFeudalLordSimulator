class_name Hostile
extends RefCounted
## What a victor may do to a settlement whose defenders he has beaten: ransack it (take what
## it has worth taking, and its prosperity drops), exterminate its people (put them to the sword), enslave them (carry them off as
## prisoners), or conquer it (it becomes his). The player chooses on the spoils screen; lords
## choose by the weights in data/lords/lords.json.

const ACTIONS := ["ransack", "exterminate", "enslave", "conquer"]


## Does `action` to settlement `m` for group `g` (led by `by`). Returns a line saying what
## happened. `player`: the player did it (a village he destroys is resettled by another people).
static func act(sim: WorldSim, action: String, m: Market, g: Group, by: Hero, player: bool) -> String:
	m.settlement["last_raider"] = "player" if player else "lord"
	match action:
		"ransack":
			var silver := Population.ransack(m)
			g.gold += silver
			return "%s is ransacked: %d silver taken." % [m.settlement["name"], silver]
		"exterminate":
			var dead := int(round(m.people * float(Population.rules()["put_to_sword"])))
			m.set_people(m.people - dead)
			return "%s is put to the sword: %d dead." % [m.settlement["name"], dead]
		"enslave":
			var n := mini(g.captive_room(), int(m.people))
			if n <= 0:
				return "No room for more captives."
			m.set_people(m.people - n)
			var a: Array = Slaves.rules()["enslaved_age"]
			for i in n:
				g.slaves.append(Slaves.make(sim.rng.randf() < 0.5, sim.rng.randi_range(int(a[0]), int(a[1])), m.culture, m.id))
			return "%d people of %s are carried off." % [n, m.settlement["name"]]
		"conquer":
			Lords.give(sim, m.id, by)
			return "%s now belongs to %s." % [m.settlement["name"], by.name]
	return ""


## A lord's pick, by weight.
static func choose(rng: RandomNumberGenerator) -> String:
	var w: Dictionary = Lords.rules()["actions"]
	var total := 0.0
	for a in ACTIONS:
		total += float(w[a])
	var x := rng.randf() * total
	for a in ACTIONS:
		x -= float(w[a])
		if x <= 0.0:
			return a
	return "ransack"

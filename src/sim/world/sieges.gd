class_name Sieges
extends RefCounted
## Sieges on the campaign map (data/campaign/sieges.json, docs/sieges.md). A besieger camps at
## a defended settlement: its levy joins its garrison behind the defences; they eat their
## stores, then go hungry, and yield after hunger_days; the besieger builds siege works
## (ladders, a ram) where the defences call for them, and assaults when he chooses. Leaving the
## settlement lifts the siege. WorldSim.sieges: settlement id -> siege record:
##   {"by": group id, "since": hour, "stores": days of food left, "hungry": days without,
##    "ladders": built, "ram": share of the ram built (1 = done), "yielded": bool}

const PATH := "res://data/campaign/sieges.json"

static var _rules := {}


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _rules


## The defences of a settlement, as sieges.json describes its kind.
static func kind_of(m: Market) -> Dictionary:
	var k: Dictionary = rules()["kinds"]
	return k.get(String(m.settlement.get("defences", "none")), k["none"])


## Defences that call for a siege (anything but none).
static func walled(m: Market) -> bool:
	return not (kind_of(m)["rings"] as Array).is_empty()


## Do the defences have a wall that ladders serve, a gate a ram serves?
static func serves(m: Market, work: String) -> bool:
	var pieces: Dictionary = rules()["pieces"]
	for ring in kind_of(m)["rings"]:
		var p: Dictionary = pieces[ring["piece"]]
		if work == "ladder" and p.get("ladders", false):
			return true
		if work == "ram" and int(ring.get("gates", 0)) > 0 and float(rules()["gate"]["hp"].get(ring["piece"], 0)) > 0.0:
			return true
	return false


static func of(sim: WorldSim, settlement_id: int) -> Dictionary:
	return sim.sieges.get(settlement_id, {})


## The siege a group is laying, if any: [settlement id, record], or [] .
static func by(sim: WorldSim, g: Group) -> Array:
	for id in sim.sieges:
		if int(sim.sieges[id]["by"]) == g.id:
			return [id, sim.sieges[id]]
	return []


## Group g lays siege to m.
static func start(sim: WorldSim, m: Market, g: Group) -> Dictionary:
	var r := rules()
	Population.call_levy(sim, m)
	var days := float(r["stores_days"].get(m.role, 20)) * float(kind_of(m).get("stores", 1.0))
	var s := {"by": g.id, "since": sim.hours, "stores": days, "hungry": 0, "ladders": 0.0, "ram": 0.0, "yielded": false}
	sim.sieges[m.id] = s
	sim.news.append("%s lays siege to %s." % [g.name, m.settlement["name"]])
	return s


## The siege of m ends (lifted, taken, or yielded): the levy goes home.
static func end(sim: WorldSim, settlement_id: int) -> void:
	sim.sieges.erase(settlement_id)
	if sim.slot_of.has(settlement_id):
		Population.disband_levy(sim, sim.market_of(settlement_id))


## Ladders the besiegers can use: one per ladder_per_men of their men, at most max.
static func ladders_wanted(g: Group) -> int:
	var w: Dictionary = rules()["works"]["ladder"]
	return mini(int(w["max"]), maxi(1, int(ceil(g.fit_count() / float(w["ladder_per_men"])))))


## Has the besieger the works the defences call for (a ladder for one in ladder_per_men of
## his men, or a ram)?
static func ready(sim: WorldSim, settlement_id: int, g: Group) -> bool:
	var s := of(sim, settlement_id)
	if s.is_empty():
		return false
	var m := sim.market_of(settlement_id)
	if serves(m, "ram") and float(s["ram"]) >= 1.0:
		return true
	if serves(m, "ladder") and float(s["ladders"]) >= ladders_wanted(g):
		return true
	return not serves(m, "ram") and not serves(m, "ladder")


## The defenders' strength multiplier when the assault isn't fought on the field: the kind's
## hold, less with the works it calls for.
static func hold(sim: WorldSim, settlement_id: int, g: Group) -> float:
	var m := sim.market_of(settlement_id)
	var h := float(kind_of(m).get("hold", 1.0))
	if ready(sim, settlement_id, g):
		h /= float(rules()["abstract"]["with_works"])
	return maxf(1.0, h)


## Every hour: the besiegers work on the siege works (ladders first, as many as they can use,
## then the ram, then more ladders); a besieger gone from the settlement lifts the siege.
static func hour(sim: WorldSim) -> void:
	var r := rules()
	var step := sim.world.hex.centre(0).distance_to(sim.world.hex.centre(sim.world.hex.neighbours(0)[0]))
	for id in sim.sieges.keys():
		var s: Dictionary = sim.sieges[id]
		var g := sim.group_by_id(int(s["by"]))
		var m := sim.market_of(id)
		if g == null or m.ruined or g.fit_count() == 0 or g.pos.distance_to(m.pos) > step * 1.2 or (g != sim.player_group and not sim.groups.has(g)):
			end(sim, id)
			if g != null and not m.ruined:
				sim.news.append("The siege of %s is lifted." % m.settlement["name"])
			continue
		var hours := g.fit_count() * float(r["work_share"]) * (1.0 + float(r["siegecraft_per_level"]) * g.party_skill("siegecraft"))
		var lw: Dictionary = r["works"]["ladder"]
		var want := ladders_wanted(g)
		var ladders := serves(m, "ladder")
		var ram := serves(m, "ram")
		while hours > 0.0:
			if ladders and float(s["ladders"]) < want:
				var need := (want - float(s["ladders"])) * float(lw["man_hours"])
				var put := minf(hours, need)
				s["ladders"] = float(s["ladders"]) + put / float(lw["man_hours"])
				hours -= put
			elif ram and float(s["ram"]) < 1.0:
				var need2 := (1.0 - float(s["ram"])) * float(r["works"]["ram"]["man_hours"])
				var put2 := minf(hours, need2)
				s["ram"] = float(s["ram"]) + put2 / float(r["works"]["ram"]["man_hours"])
				hours -= put2
			elif ladders and float(s["ladders"]) < float(lw["max"]):
				s["ladders"] = minf(float(lw["max"]), float(s["ladders"]) + hours / float(lw["man_hours"]))
				hours = 0.0
			else:
				break


## Every day: the defenders eat; with nothing left they go hungry, lose heart and men, and
## yield after hunger_days. Returns the ids of the settlements that yielded today.
static func day(sim: WorldSim) -> Array:
	var r := rules()
	var out := []
	for id in sim.sieges.keys():
		var s: Dictionary = sim.sieges[id]
		if s["yielded"]:
			continue
		s["stores"] = float(s["stores"]) - 1.0
		if float(s["stores"]) >= 0.0:
			continue
		s["hungry"] = int(s["hungry"]) + 1
		var gar: Group = sim.garrisons.get(id)
		if gar != null:
			gar.morale = maxf(0.0, gar.morale + float(r["hunger_morale_per_day"]))
			for k in gar.troops.keys():
				var n := int(round(gar.fit(k) * float(r["hunger_desert_per_day"])))
				if n > 0:
					gar.remove_men(sim.units, k, n)
		if int(s["hungry"]) >= int(r["hunger_days"]) or (gar != null and gar.fit_count() == 0):
			s["yielded"] = true
			out.append(id)
			sim.news.append("%s, starving, yields." % sim.market_of(id).settlement["name"])
	return out


## The defenders lay down their arms: the garrison is no more (the levy goes home); the
## settlement lies open to the besieger.
static func yield_to(sim: WorldSim, settlement_id: int) -> void:
	var gar: Group = sim.garrisons.get(settlement_id)
	Population.disband_levy(sim, sim.market_of(settlement_id))
	if gar != null:
		for k in gar.troops.keys():
			gar.remove_men(sim.units, k, int(gar.troops[k]))
	sim.sieges.erase(settlement_id)

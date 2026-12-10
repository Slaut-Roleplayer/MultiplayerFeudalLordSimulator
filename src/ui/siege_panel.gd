class_name SiegePanel
extends PanelBase
## The player's siege of a settlement (Sieges): its defences and defenders, their stores, the
## siege works built so far; assault, or lift the siege. Time runs while it is open or closed:
## the band stays camped as long as it doesn't march off.

signal assault(settlement_id: int)
signal lift(settlement_id: int)

var sim: WorldSim
var me: Group
var settlement_id := -1


func panel_size() -> Vector2:
	return Vector2(620, 420)


func open(p_sim: WorldSim, p_me: Group, id: int) -> void:
	sim = p_sim
	me = p_me
	settlement_id = id
	refresh()
	visible = true


func refresh() -> void:
	clear()
	var s := Sieges.of(sim, settlement_id)
	var m := sim.market_of(settlement_id)
	title("The siege of %s" % m.settlement["name"], "Close")
	if s.is_empty():
		_body.add_child(label("There is no siege here now.", MUTED, 14))
		return
	var k := Sieges.kind_of(m)
	_body.add_child(label("Defences: %s" % m.settlement.get("defences", "none"), TEXT, 15))
	var gar: Group = sim.garrisons.get(settlement_id)
	var men := gar.fit_count() if gar != null else 0
	_body.add_child(label("Defenders: %d men, spirits %d" % [men, gar.morale if gar != null else 0], TEXT, 15))
	var stores := float(s["stores"])
	var food := "food for about %d days" % ceili(stores) if stores > 0.0 else "starving for %d days (they yield after %d)" % [int(s["hungry"]), int(Sieges.rules()["hunger_days"])]
	_body.add_child(label("Their stores: %s" % food, BAD if stores <= 0.0 else TEXT, 15))
	var days := (sim.hours - float(s["since"])) / 24.0
	_body.add_child(label("Besieged for %.1f days" % days, MUTED, 14))
	_body.add_child(label("Siege works", TEXT, 17))
	var any := false
	if Sieges.serves(m, "ladder"):
		any = true
		_body.add_child(label("Ladders: %d (one for every %d of your men: %d)" % [int(s["ladders"]), int(Sieges.rules()["works"]["ladder"]["ladder_per_men"]), Sieges.ladders_wanted(me)], TEXT, 14))
	if Sieges.serves(m, "ram"):
		any = true
		_body.add_child(label("Ram: %s" % ("ready" if float(s["ram"]) >= 1.0 else "%d%% built" % roundi(float(s["ram"]) * 100.0)), TEXT, 14))
	if not any:
		_body.add_child(label("Nothing to build: these defences are crossed, cut or climbed by hand.", MUTED, 14))
	_body.add_child(label("Your men build while the days pass (Siegecraft: %d).%s" % [me.party_skill("siegecraft"), "" if Sieges.ready(sim, settlement_id, me) else " Not ready yet: an assault now goes in without them."], MUTED, 13))
	if k.get("fear", 0) > 0:
		_body.add_child(label("Skulls on poles look down from the stockade.", MUTED, 13))
	var row := HBoxContainer.new()
	row.add_child(button("Assault", func() -> void: assault.emit(settlement_id)))
	row.add_child(button("Lift the siege", func() -> void: lift.emit(settlement_id)))
	_body.add_child(row)

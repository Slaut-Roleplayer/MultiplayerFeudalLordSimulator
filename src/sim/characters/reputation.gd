class_name Reputation
extends RefCounted
## Prestige and honor per culture, relations per character (data/characters/reputation.json,
## docs/reputation.md). The numbers live on the Hero; this reads and changes them.

const PATH := "res://data/characters/reputation.json"

static var _data := {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _data


static func _clamp(x: int) -> int:
	var r: Array = data()["range"]
	return clampi(x, int(r[0]), int(r[1]))


## Prestige with a culture, in parts: {"name", "clothes", "slaves", "total"}. The slaves at
## your arms are the band's slave women, up to two.
static func prestige(h: Hero, g: Group, culture: String) -> Dictionary:
	var p: Dictionary = data()["prestige"]
	var nm := int(h.prestige.get(culture, 0))
	var cl := 0
	var worn: String = h.equipment.get("clothes", "")
	if UnitDB.is_clothes(worn):
		cl = int(p["clothes"][clampi(int(worn.split("/")[1]), 0, p["clothes"].size() - 1)])
	var sl := 0
	if g != null:
		sl = mini(g.slaves, int(p["slaves_at_arm"])) * int(p["per_slave_at_arm"])
	return {"name": nm, "clothes": cl, "slaves": sl, "total": _clamp(nm + cl + sl)}


static func add_prestige(h: Hero, culture: String, d: int) -> void:
	h.prestige[culture] = _clamp(int(h.prestige.get(culture, 0)) + d)


static func honor(h: Hero, culture: String) -> int:
	return int(h.honor.get(culture, 0))


static func add_honor(h: Hero, culture: String, d: int) -> void:
	h.honor[culture] = _clamp(honor(h, culture) + d)


static func relation(h: Hero, other_id: int) -> int:
	return int(h.relations.get(other_id, 0))


static func add_relation(h: Hero, other_id: int, d: int) -> void:
	h.relations[other_id] = _clamp(relation(h, other_id) + d)


## Puts on clothes from the band's spare items; what was worn goes back to them.
static func wear(h: Hero, g: Group, id: String) -> bool:
	if not UnitDB.is_clothes(id) or int(g.items.get(id, 0)) < 1:
		return false
	g.add_item(id, -1)
	var old: String = h.equipment.get("clothes", "")
	if old != "":
		g.add_item(old, 1)
	h.equipment["clothes"] = id
	return true

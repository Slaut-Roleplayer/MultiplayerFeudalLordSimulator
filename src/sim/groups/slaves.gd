class_name Slaves
extends RefCounted
## The band's unnamed slaves (rules: "slaves" in data/units/upkeep.json). Each is a record:
## {"female": bool, "age": int, "culture": String}, and "from" (a settlement id) for people
## carried off from a settlement. Named people are characters (Hero).


static func rules() -> Dictionary:
	return Upkeep.rules()["slaves"]


static func make(female: bool, age: int, culture: String, from := -1) -> Dictionary:
	var s := {"female": female, "age": age, "culture": culture}
	if from >= 0:
		s["from"] = from
	return s


## A slave as markets sell them: young, of the market's people.
static func bought(rng: RandomNumberGenerator, culture: String, female := true) -> Dictionary:
	var a: Array = rules()["bought_age"]
	return make(female, rng.randi_range(int(a[0]), int(a[1])), culture)


## A value read off a curve of [age, value] points, straight between them.
static func _curve(points: Array, age: float) -> float:
	if age <= float(points[0][0]):
		return float(points[0][1])
	for i in range(1, points.size()):
		var p0: Array = points[i - 1]
		var p1: Array = points[i]
		if age <= float(p1[0]):
			var t := (age - float(p0[0])) / maxf(0.001, float(p1[0]) - float(p0[0]))
			return lerpf(float(p0[1]), float(p1[1]), t)
	return float(points[-1][1])


static func morale_weight(age: int) -> float:
	return _curve(rules()["morale_by_age"], age)


## × a slave's price for age.
static func price_factor(age: int) -> float:
	return _curve(rules()["price_by_age"], age)


## What the band's slaves and owned people travelling with it do for its morale: each
## lifts the troops who want that gender fully, the others by same_gender, by age.
static func morale(g: Group, units: UnitDB) -> float:
	var fit := g.fit_count()
	if fit == 0:
		return 0.0
	var women := 0
	for k in g.troops:
		if units.unit(k).get("female", false):
			women += g.fit(k)
	var ws := float(women) / fit
	var ms := 1.0 - ws
	var same := float(rules()["same_gender"])
	var v := 0.0
	var people := []
	for s in g.slaves:
		people.append([bool(s["female"]), int(s["age"])])
	for h in g.household:
		if h.owner != 0:
			people.append([h.female, h.age])
	for p in people:
		var wants := (ms + same * ws) if p[0] else (ws + same * ms)
		v += morale_weight(p[1]) * wants
	if v <= 0.0:
		return 0.0
	return minf(float(rules()["max"]), float(rules()["per_slave_share"]) * v / fit)


static func describe(g: Group) -> String:
	if g.slaves.is_empty():
		return ""
	var w := 0
	var lo := 999
	var hi := 0
	for s in g.slaves:
		w += 1 if s["female"] else 0
		lo = mini(lo, int(s["age"]))
		hi = maxi(hi, int(s["age"]))
	var m := g.slaves.size() - w
	var parts := PackedStringArray()
	if w > 0:
		parts.append("%d wom%s" % [w, "an" if w == 1 else "en"])
	if m > 0:
		parts.append("%d m%s" % [m, "an" if m == 1 else "en"])
	return "%s, aged %d-%d" % [" and ".join(parts), lo, hi] if lo != hi else "%s, aged %d" % [" and ".join(parts), lo]

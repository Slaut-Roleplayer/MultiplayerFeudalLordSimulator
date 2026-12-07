class_name CoatOfArms
extends Resource
## A coat of arms as plain data: a field (maybe divided), an ordinary and charges.
##
## to_code() gives a short string such as "per_pale.gu.or.chief.az.tower.3.ar".
## That string is all the network needs to send: every client draws the shield itself.

@export var division := "plain"
@export var t1 := "gules"
@export var t2 := "or"
@export var ordinary := "none"
@export var t_ord := "argent"
@export var charge := "none"
@export_range(1, 3) var count := 1
@export var t_charge := "or"


func duplicate_arms() -> CoatOfArms:
	var c := CoatOfArms.new()
	c.division = division
	c.t1 = t1
	c.t2 = t2
	c.ordinary = ordinary
	c.t_ord = t_ord
	c.charge = charge
	c.count = count
	c.t_charge = t_charge
	return c


# --- Codes -----------------------------------------------------------------

func to_code() -> String:
	return "%s.%s.%s.%s.%s.%s.%d.%s" % [
		division, Heraldry.code_of(t1), Heraldry.code_of(t2),
		ordinary, Heraldry.code_of(t_ord),
		charge, count, Heraldry.code_of(t_charge),
	]


## Parses a code from to_code(). Returns null if anything is off.
static func from_code(code: String) -> CoatOfArms:
	var p := code.strip_edges().to_lower().split(".")
	if p.size() != 8:
		return null
	var a := CoatOfArms.new()
	if p[0] not in Heraldry.DIVISIONS or p[3] not in Heraldry.ORDINARIES:
		return null
	if p[5] != "none" and p[5] not in ChargeLibrary.ids():
		return null
	if not p[6].is_valid_int():
		return null
	a.division = p[0]
	a.ordinary = p[3]
	a.charge = p[5]
	a.count = clampi(p[6].to_int(), 1, 3)
	a.t1 = Heraldry.tincture_from_code(p[1])
	a.t2 = Heraldry.tincture_from_code(p[2])
	a.t_ord = Heraldry.tincture_from_code(p[4])
	a.t_charge = Heraldry.tincture_from_code(p[7])
	if "" in [a.t1, a.t2, a.t_ord, a.t_charge]:
		return null
	return a


# --- Blazon ----------------------------------------------------------------

## The arms described in (simplified) heraldic English,
## e.g. "Per pale gules and or, a fess azure between three mullets argent".
func blazon() -> String:
	var parts := PackedStringArray()
	if division == "plain":
		parts.append(t1.capitalize())
	else:
		parts.append("%s %s and %s" % [Heraldry.DIVISION_WORDS[division], t1, t2])

	var charges := ""
	if charge != "none":
		var name := ChargeLibrary.display_name(charge, count > 1)
		var lead: String = ["a", "two", "three"][clampi(count, 1, 3) - 1]
		if count == 1 and name.substr(0, 1) in ["a", "e", "i", "o", "u"]:
			lead = "an"
		charges = "%s %s %s" % [lead, name, t_charge]

	var ord := ""
	if ordinary != "none":
		ord = "a %s %s" % [Heraldry.ORDINARY_WORDS[ordinary], t_ord]

	match ordinary:
		"none":
			if charges != "":
				parts.append(charges)
		"chief", "bordure":
			if charges != "":
				parts.append(charges)
			parts.append(ord)
		_:
			if charges != "" and count == 3 and ordinary in Heraldry.BETWEEN_ORDINARIES:
				if t_charge == t_ord: # heralds don't repeat a tincture
					charges = charges.trim_suffix(" " + t_charge) + " of the same"
				parts.append(ord + " between " + charges)
			else:
				parts.append(ord)
				if charges != "":
					parts.append("overall " + charges)
	return ", ".join(parts)


# --- Rule of tincture --------------------------------------------------------

## Human-readable problems: colour on colour, metal on metal, things that vanish.
func tincture_warnings() -> PackedStringArray:
	var w := PackedStringArray()
	var divided := division != "plain"
	if divided and t1 == t2:
		w.append("Both parts of the field are %s, so the division vanishes." % t1)

	if ordinary != "none":
		var ord_name: String = Heraldry.ORDINARY_WORDS[ordinary]
		if not divided:
			if t_ord == t1:
				w.append("The %s is the same tincture as the field." % ord_name)
			elif Heraldry.is_metal(t_ord) == Heraldry.is_metal(t1):
				w.append("Rule of tincture: %s %s on %s (%s on %s)." % [ord_name, t_ord, t1, Heraldry.kind_of(t_ord), Heraldry.kind_of(t1)])
		elif t_ord == t1 or t_ord == t2:
			w.append("The %s partly blends into the field." % ord_name)

	if charge != "none":
		var on_field := ordinary in ["none", "chief", "bordure"] or (ordinary in Heraldry.BETWEEN_ORDINARIES and count == 3)
		if on_field and not divided:
			if t_charge == t1:
				w.append("The charges are the same tincture as the field.")
			elif Heraldry.is_metal(t_charge) == Heraldry.is_metal(t1):
				w.append("Rule of tincture: %s on %s (%s on %s)." % [t_charge, t1, Heraldry.kind_of(t_charge), Heraldry.kind_of(t1)])
		elif on_field and (t_charge == t1 or t_charge == t2):
			w.append("The charges partly blend into the field.")
	return w


# --- Generation --------------------------------------------------------------

## Rolls a coat of arms that respects the rule of tincture.
## The same seed always gives the same arms.
static func random(rng: RandomNumberGenerator) -> CoatOfArms:
	var a := CoatOfArms.new()
	a.t1 = _pick(rng, Heraldry.TINCTURES)
	var metal_field := Heraldry.is_metal(a.t1)
	var contrast: Array = Heraldry.COLOURS if metal_field else Heraldry.METALS

	a.division = _weighted(rng, {
		"plain": 40, "per_pale": 8, "per_fess": 8, "per_bend": 6, "per_bend_sinister": 3,
		"per_chevron": 5, "per_saltire": 3, "quarterly": 8,
		"paly": 3, "barry": 3, "bendy": 3, "chequy": 3, "gyronny": 3,
	})
	var divided := a.division != "plain"
	var busy := a.division in Heraldry.BUSY_DIVISIONS
	a.t2 = _pick(rng, contrast)

	if busy:
		a.ordinary = _weighted(rng, {"none": 60, "chief": 20, "bordure": 20})
	else:
		a.ordinary = _weighted(rng, {
			"none": 45, "chief": 10, "fess": 8, "pale": 5, "bend": 7, "bend_sinister": 2,
			"cross": 7, "saltire": 5, "chevron": 7, "bordure": 6,
		})
	if divided:
		a.t_ord = _pick(rng, _excluding(Heraldry.TINCTURES, [a.t1, a.t2]))
	else:
		a.t_ord = _pick(rng, contrast)

	# Charges: only where they read well.
	var room := a.ordinary in ["none", "chief", "bordure"] or a.ordinary in Heraldry.BETWEEN_ORDINARIES
	var chance := 0.0
	if room and not busy:
		chance = 0.85 if (a.ordinary == "none" and not divided) else 0.5
	if rng.randf() < chance:
		a.charge = _pick(rng, ChargeLibrary.ids())
		if a.ordinary in Heraldry.BETWEEN_ORDINARIES:
			a.count = 3
		elif divided:
			a.count = 1
		else:
			a.count = int(_weighted(rng, {"1": 55, "2": 12, "3": 33}))
		if divided:
			a.t_charge = _pick(rng, _excluding(Heraldry.TINCTURES, [a.t1, a.t2]))
		else:
			a.t_charge = _pick(rng, contrast)

	# Never leave a shield completely plain.
	if not divided and a.ordinary == "none" and a.charge == "none":
		a.charge = _pick(rng, ChargeLibrary.ids())
		a.t_charge = _pick(rng, contrast)
	return a


## A cadet branch: the same arms with one small, legal change
## (a bordure, a different number of charges, a recoloured element).
func differenced(rng: RandomNumberGenerator) -> CoatOfArms:
	var d := duplicate_arms()
	var options := []
	if ordinary == "none" and division not in Heraldry.BUSY_DIVISIONS:
		options.append("bordure")
	if charge != "none":
		options.append_array(["count", "charge_tincture"])
	if ordinary not in ["none", "bordure"]:
		options.append("ordinary_tincture")
	if division != "plain":
		options.append("swap_field")
	if options.is_empty():
		options.append("ordinary_tincture")

	var divided := division != "plain"
	var field: Array = [t1, t2] if divided else [t1]
	match _pick(rng, options):
		"bordure":
			d.ordinary = "bordure"
			if divided:
				d.t_ord = _pick(rng, _excluding(Heraldry.TINCTURES, field + [t_charge]))
			else:
				var pool: Array = Heraldry.COLOURS if Heraldry.is_metal(t1) else Heraldry.METALS
				var nicer := _excluding(pool, [t_charge])
				d.t_ord = _pick(rng, nicer if not nicer.is_empty() else pool)
		"count":
			d.count = _pick(rng, _excluding([1, 2, 3], [count]))
		"charge_tincture":
			d.t_charge = _recolour(rng, t_charge, field)
		"ordinary_tincture":
			d.t_ord = _recolour(rng, t_ord, field)
		"swap_field":
			d.t1 = t2
			d.t2 = t1
	return d


## A new tincture for an element sitting on `field`: same kind (metal or colour)
## when possible, so the rule of tincture still holds; never one of the field's own.
static func _recolour(rng: RandomNumberGenerator, t: String, field: Array) -> String:
	var pool: Array = Heraldry.METALS if Heraldry.is_metal(t) else Heraldry.COLOURS
	var options := _excluding(pool, field + [t])
	if options.is_empty() and field.size() > 1:
		options = _excluding(Heraldry.TINCTURES, field + [t])
	if options.is_empty():
		return t
	return _pick(rng, options)


static func _pick(rng: RandomNumberGenerator, items: Array) -> Variant:
	return items[rng.randi_range(0, items.size() - 1)]


static func _excluding(items: Array, banned: Array) -> Array:
	return items.filter(func(x): return x not in banned)


static func _weighted(rng: RandomNumberGenerator, weights: Dictionary) -> String:
	var total := 0
	for k in weights:
		total += int(weights[k])
	var roll := rng.randi_range(1, total)
	for k in weights:
		roll -= int(weights[k])
		if roll <= 0:
			return k
	return weights.keys()[0]

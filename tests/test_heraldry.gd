extends SceneTree
## Headless checks for the heraldry code. Run from the project folder:
##   godot --headless --script res://tests/test_heraldry.gd

var failures := 0


func _init() -> void:
	_test_codes_round_trip()
	_test_generator_obeys_tincture_rule()
	_test_same_seed_same_arms()
	_test_every_charge_has_a_shape()
	_test_bad_codes_rejected()
	_print_samples()
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: " + what)


func _test_codes_round_trip() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for i in 3000:
		var a := CoatOfArms.random(rng)
		var code := a.to_code()
		var b := CoatOfArms.from_code(code)
		check(b != null and b.to_code() == code, "round trip " + code)
		check(a.blazon() != "", "blazon for " + code)


func _test_generator_obeys_tincture_rule() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var bad := 0
	for i in 3000:
		var a := CoatOfArms.random(rng)
		var w := a.tincture_warnings()
		if not w.is_empty():
			bad += 1
			if bad <= 5:
				printerr("  %s -> %s" % [a.to_code(), w])
		var d := a.differenced(rng)
		var dw := d.tincture_warnings()
		if not dw.is_empty() and bad <= 5:
			printerr("  cadet %s -> %s" % [d.to_code(), dw])
		check(dw.is_empty(), "cadet of %s breaks the rules: %s" % [a.to_code(), d.to_code()])
	check(bad == 0, "%d generated arms break the rule of tincture" % bad)


func _test_same_seed_same_arms() -> void:
	var r1 := RandomNumberGenerator.new()
	var r2 := RandomNumberGenerator.new()
	r1.seed = 123456
	r2.seed = 123456
	for i in 50:
		check(CoatOfArms.random(r1).to_code() == CoatOfArms.random(r2).to_code(), "determinism")


func _test_every_charge_has_a_shape() -> void:
	for id in ChargeLibrary.ids():
		check(ChargeLibrary.has_shape(id), "charge has no shape: " + id)


func _test_bad_codes_rejected() -> void:
	for code in ["", "plain.gu", "plain.xx.or.none.ar.none.1.ar", "wavy.gu.or.none.ar.none.1.ar", "plain.gu.or.none.ar.dragon.1.ar", "plain.gu.or.none.ar.mullet.x.ar"]:
		check(CoatOfArms.from_code(code) == null, "should reject '%s'" % code)


func _print_samples() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	for i in 12:
		var a := CoatOfArms.random(rng)
		print("%-48s %s" % [a.to_code(), a.blazon()])

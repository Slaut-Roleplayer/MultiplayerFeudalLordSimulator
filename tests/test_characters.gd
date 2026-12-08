extends SceneTree
## Checks the character rules: caps, points, levels, generation and saving.
##   godot --headless --script res://tests/test_characters.gd

var failures := 0


func _init() -> void:
	var r := CharacterRules.get_shared()
	check(r.attributes.size() == 4, "four attributes")
	check(r.skills.size() >= 20, "a full skill list")
	for s in r.skills:
		check(r.skill_attribute(s) in r.attributes, "%s: unknown attribute" % s)
		check(r.skill_scope(s) in ["personal", "party", "leader"], "%s: odd scope" % s)
	for b in r.data["builds"]:
		if b.begins_with("_"):
			continue
		var build: Dictionary = r.data["builds"][b]
		for s in build["skills"]:
			check(s in r.skills, "build %s: unknown skill %s" % [b, s])
		for p in build["proficiencies"]:
			check(p in r.proficiencies, "build %s: unknown proficiency %s" % [b, p])
	var last := -1
	for lv in range(1, r.max_level() + 1):
		check(r.xp_for_level(lv) > last, "experience must grow with level")
		last = r.xp_for_level(lv)

	# a new character: caps, spending, intelligence giving skill points
	var h := Hero.new()
	check(h.level == 1 and h.attribute("strength") == 4, "fresh character")
	check(h.skill_cap("toughness") == 1, "4 strength allows toughness 1")
	check(h.raise_skill("toughness"), "can take toughness 1")
	check(not h.can_raise_skill("toughness"), "toughness capped at 1 with 4 strength")
	var sp := h.skill_points
	h.raise_attribute("intelligence")
	check(h.skill_points == sp + 1, "intelligence gives a skill point")
	h.raise_attribute("strength")
	h.raise_attribute("strength")
	check(h.attribute("strength") == 6 and h.skill_cap("toughness") == 2, "6 strength allows toughness 2")
	check(h.max_hp() == 35 + 6 + 2, "hit points from strength and toughness")
	var gained := h.add_xp(r.xp_for_level(5))
	check(h.level == 5 and gained == 4, "levels from experience")
	check(h.proficiency_cap() == 60, "proficiency cap without weapon mastery")

	# generated characters spend every point they can, within caps
	var units := UnitDB.load_default()
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for role in ["trader", "warrior", "lord", "scout", "healer"]:
		for k in 20:
			var g := Hero.generate(rng, units, k, "torc", role)
			check(g.attribute_points == 0, "%s keeps attribute points" % role)
			for s in r.skills:
				check(g.skill(s) <= g.skill_cap(s), "%s over the cap in %s" % [role, s])
			for p in r.proficiencies:
				check(g.proficiency(p) <= maxi(g.proficiency_cap(), 15), "%s over the weapon cap" % role)
	var trader := Hero.generate(rng, units, 99, "irami", "trader")
	check(trader.skill("trade") >= 2, "a trader knows trade")
	print("sample trader: %s, level %d, trade %d, wayfinding %d, logistics %d, int %d, cha %d" % [
		trader.name, trader.level, trader.skill("trade"), trader.skill("wayfinding"),
		trader.skill("logistics"), trader.attribute("intelligence"), trader.attribute("charisma")])
	var lord := Hero.generate(rng, units, 98, "ulus", "lord")
	print("sample lord: %s, level %d, leadership %d, leads %d men" % [lord.name, lord.level, lord.skill("leadership"), lord.party_limit()])

	# saving
	var back := Hero.from_dict(JSON.parse_string(JSON.stringify(lord.to_dict())))
	check(back.level == lord.level and back.skills == lord.skills and back.attributes == lord.attributes
		and back.proficiencies == lord.proficiencies and back.name == lord.name, "save and load")

	# party skills: the best hero for party skills, the leader for leader skills
	var g := Group.new()
	var a := Hero.new()
	var b := Hero.new()
	a.skills["wayfinding"] = 1
	b.skills["wayfinding"] = 4
	a.skills["leadership"] = 2
	b.skills["leadership"] = 5
	g.heroes = [a, b]
	check(g.party_skill("wayfinding") == 4, "party skill from the best hero")
	check(g.party_skill("leadership") == 2, "leader skill from the leader")
	check(g.party_skill("toughness") == 0, "personal skills don't help a party")
	g.apply_skills(20.0, 300.0)
	check(is_equal_approx(g.speed, 20.0 * 1.12), "wayfinding speeds the party")

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

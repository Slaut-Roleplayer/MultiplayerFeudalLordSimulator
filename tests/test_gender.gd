extends SceneTree
## Gender laws: clans per culture in the given shares; prestige for the gender held low;
## lords' families by their clan's law; heirs; births to owned partners.
##   godot --headless --script res://tests/test_gender.gd

var failures := 0


func _init() -> void:
	var w := WorldData.load_default()
	var sim := WorldSim.new()
	sim.setup(w)
	var by := {}
	for id in w.clans:
		var c: Dictionary = w.clans[id]
		check(c.has("gender_law"), "every clan has a gender law")
		if not by.has(c["faction"]):
			by[c["faction"]] = {"amazonian": 0, "egalitarian": 0, "supramisogynistic": 0, "n": 0}
		by[c["faction"]][c["gender_law"]] += 1
		by[c["faction"]]["n"] += 1
	for culture in by:
		var b: Dictionary = by[culture]
		print("%s: %d clans: %d amazonian, %d egalitarian, %d supra-misogynistic" % [culture, b["n"], b["amazonian"], b["egalitarian"], b["supramisogynistic"]])
		if int(b["n"]) >= 9:
			var n := float(b["n"])
			check(b["amazonian"] / n >= 0.1 and b["amazonian"] / n <= 0.35, culture + ": amazonian share")
			check(b["egalitarian"] / n >= 0.1 and b["egalitarian"] / n <= 0.3, culture + ": egalitarian share")
			check(b["supramisogynistic"] / n >= 0.4 and b["supramisogynistic"] / n <= 0.75, culture + ": supra-misogynistic share")

	var woman := Hero.new()
	woman.female = true
	var man := Hero.new()
	print("prestige among the ulus: a woman %d, a man %d" % [Reputation.prestige(woman, "ulus")["total"], Reputation.prestige(man, "ulus")["total"]])
	check(Reputation.prestige(woman, "ulus")["total"] < -20, "being a woman is a prestige massacre where most clans are supra-misogynistic")
	check(Reputation.prestige(man, "ulus")["total"] < 0 and Reputation.prestige(man, "ulus")["total"] > Reputation.prestige(woman, "ulus")["total"], "and being a man costs some where clans are amazonian")

	var seen := {"supramisogynistic": 0, "amazonian": 0, "egalitarian": 0}
	for a in sim.armies.values():
		var lord: Hero = a.leader()
		var law := Gender.law_of(w, lord.clan)
		seen[law] += 1
		match law:
			"supramisogynistic":
				check(not lord.female, "a supra-misogynistic clan's lord is a man")
				check(lord.spouse == 0 and not lord.owned.is_empty(), "who owns his women")
				for id in lord.owned:
					check(sim.character(id).female and sim.character(id).owner == lord.id, "women, owned by him")
			"amazonian":
				check(lord.female, "an amazonian clan's lord is a woman")
				for id in lord.owned:
					check(not sim.character(id).female, "who owns men")
			"egalitarian":
				check(lord.owned.is_empty(), "among equals nobody is owned")
	print("lords by law: %s" % str(seen))
	var from_houses := 0
	var slaves := 0
	var example := ""
	for a in sim.armies.values():
		var lord: Hero = a.leader()
		for id in lord.owned:
			var o := sim.character(id)
			check(o.name != "" and sim.characters.has(o.id), "owned people are characters with names")
			if o.slave:
				slaves += 1
			elif o.father != 0:
				from_houses += 1
				if example == "":
					example = "%s owns %s, daughter of %s" % [lord.name, o.name, sim.character(o.father).name] if o.female else "%s owns %s, son of %s" % [lord.name, o.name, sim.character(o.father).name]
	print("owned: %d from other houses, %d slaves; e.g. %s" % [from_houses, slaves, example])
	check(from_houses > 0 and slaves > 0, "some from other lords' houses, some slaves")
	# in owning clans, everyone of the gender held low belongs to someone living, from birth
	_check_property(sim, w, "at the start")
	var heirs_ok := 0
	for a in sim.armies.values().duplicate():
		var l: Hero = a.leader()
		if l.alive and Gender.owns(Gender.law_of(w, l.clan)) and l.owned.size() >= 2 and not Lords.claimants(sim, l).is_empty():
			var owned_before := l.owned.duplicate()
			var claim := Lords.claimants(sim, l)
			Lords.die(sim, l)
			for id in owned_before:
				var o := sim.character(id)
				if o.alive and o.id not in claim.map(func(c: Hero) -> int: return c.id):
					check(claim.any(func(c: Hero) -> bool: return c.id == o.owner), "%s passes to an heir" % o.name)
			heirs_ok += 1
			if heirs_ok >= 5:
				break
	check(heirs_ok > 0, "owners died and their people were inherited")
	_check_property(sim, w, "after deaths")

	var husbands_outside := 0
	for id in sim.characters:
		var h: Hero = sim.characters[id]
		if h.spouse != 0 and Gender.owns(Gender.law_of(w, h.clan)) and h.holdings.size() > 0:
			husbands_outside += 1
	check(husbands_outside == 0, "no lord has a spouse outside egalitarian clans")
	check(seen["amazonian"] > 0 and seen["egalitarian"] > 0 and seen["supramisogynistic"] > 0, "lords under every law")

	# heirs and births by law
	for a in sim.armies.values():
		var lord: Hero = a.leader()
		if Gender.law_of(w, lord.clan) == "amazonian":
			var h := Lords.heir_of(sim, lord)
			var has_daughter := false
			for id in lord.children:
				var c := sim.character(id)
				if c.alive and c.female:
					has_daughter = true
			if has_daughter:
				check(h.female, "an amazonian heir is a daughter when there is one")
				break
	var kids0 := 0
	for a in sim.armies.values():
		kids0 += (a.leader() as Hero).children.size()
	for y in 5:
		Lords.year(sim)
	var kids1 := 0
	for a in sim.armies.values():
		kids1 += (a.leader() as Hero).children.size()
	check(kids1 > kids0, "children keep being born (%d -> %d)" % [kids0, kids1])
	# troops: women in amazonian clans, men in supra-misogynistic ones, a few among equals
	var share := {"amazonian": [0, 0], "supramisogynistic": [0, 0], "egalitarian": [0, 0]}
	for id in sim.garrisons:
		var gg: Group = sim.garrisons[id]
		var law := Gender.law_of(w, sim.world.by_id[id].get("clan", ""))
		for k in gg.troops:
			share[law][0] += int(gg.troops[k]) if sim.units.unit(k)["female"] else 0
			share[law][1] += int(gg.troops[k])
	for law in share:
		print("%s garrisons: %d women of %d" % [law, share[law][0], share[law][1]])
	check(share["amazonian"][0] == share["amazonian"][1] and share["amazonian"][1] > 0, "amazonian garrisons are women")
	check(share["supramisogynistic"][0] == 0, "supra-misogynistic garrisons are men")
	var eq: float = float(share["egalitarian"][0]) / maxf(1.0, share["egalitarian"][1])
	check(eq > 0.03 and eq < 0.2, "among equals, women are few (%.2f)" % eq)

	var opinions := {}
	for id in sim.characters:
		var h: Hero = sim.characters[id]
		if h.noble:
			opinions[h.gender_opinion] = int(opinions.get(h.gender_opinion, 0)) + 1
	print("nobles' gender opinions: %s" % str(opinions))
	check(opinions.size() == 3, "characters hold their own opinions")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func _check_property(sim: WorldSim, w: WorldData, when: String) -> void:
	var low := 0
	var unowned := 0
	for id in sim.characters:
		var h: Hero = sim.characters[id]
		if not h.alive or not h.noble or h.clan == "" or not h.holdings.is_empty() or h.spouse != 0:
			continue # (a daughter given to a lord of an egalitarian clan is his wife now)
		var law := Gender.law_of(w, h.clan)
		if Gender.owns(law) and not Gender.is_favoured(law, h.female):
			low += 1
			var o := sim.character(h.owner)
			if o == null or not o.alive:
				unowned += 1
				if unowned <= 3:
					var f := sim.character(h.father)
					print("  unowned: %s (%s, %d) owner %d, father %s alive %s, partner %s, slave %s" % [h.name, "f" if h.female else "m", h.age, h.owner, f.name if f else "-", f.alive if f else false, h.partner, h.slave])
	print("%s: %d people of the gender held low in owning clans, %d without a living owner" % [when, low, unowned])
	check(unowned == 0, "all of them belong to someone (%s)" % when)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)

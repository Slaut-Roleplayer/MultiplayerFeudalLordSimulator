class_name EconomyDB
extends RefCounted
## Static economy data: goods, workshop recipes, what the source world's products mean,
## and what each people consumes. Goods are addressed by index for speed:
## every per-good array (stock, prices...) is a PackedFloat32Array of length count().

const DIR := "res://data/economy/"

var goods: Array[Dictionary] = []
var index := {} # good id -> int
var base_price := PackedFloat32Array()
var weight := PackedFloat32Array()
var decay := PackedFloat32Array()
var is_luxury := PackedByteArray()
var is_food := PackedByteArray()

var recipes: Array[Dictionary] = [] # {id, output: int, rate, variants: [{inputs: [[g, amt]...], yield}]}
var recipe_index := {}
var products := {} # source product string -> {good: int, rate} or {workshop: int}
var livelihood_food := {} # keyword -> {good index: share}
var livelihood_goods := {} # keyword -> {good index: units per day per 1000}
var food_status := {}
var cultures := {} # id -> {food: PackedFloat32Array, needs: PackedFloat32Array}
var exotic_luxury := 0.004
var town_extra := 1.6


static func load_default() -> EconomyDB:
	var db := EconomyDB.new()
	db._load()
	return db


func count() -> int:
	return goods.size()


func zeros() -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(goods.size())
	a.fill(0.0)
	return a


func gi(id: String) -> int:
	return index.get(id, -1)


func good_name(g: int) -> String:
	return goods[g]["name"]


func _load() -> void:
	var gd: Dictionary = _json(DIR + "goods.json")
	for g in gd["goods"]:
		index[g["id"]] = goods.size()
		goods.append(g)
		base_price.append(float(g["price"]))
		weight.append(float(g["weight"]))
		decay.append(float(g["decay"]))
		is_luxury.append(1 if g["cat"] == "luxury" else 0)
		is_food.append(1 if g["cat"] == "food" else 0)

	var rd: Dictionary = _json(DIR + "recipes.json")
	for r in rd["recipes"]:
		var variants := []
		for v in r["variants"]:
			var inputs := []
			for k in v["inputs"]:
				inputs.append([gi(k), float(v["inputs"][k])])
			variants.append({"inputs": inputs, "yield": float(v["yield"])})
		recipe_index[r["id"]] = recipes.size()
		recipes.append({"id": r["id"], "output": gi(r["output"]), "rate": float(r["rate"]), "variants": variants})

	var pd: Dictionary = _json(DIR + "products.json")
	for k in pd["products"]:
		var p: Dictionary = pd["products"][k]
		if p.has("good"):
			products[k] = {"good": gi(p["good"]), "rate": float(p["rate"])}
		else:
			products[k] = {"workshop": recipe_index[p["workshop"]]}
	for k in pd["livelihood_food"]:
		if k.begins_with("_"):
			continue
		var shares := {}
		for g in pd["livelihood_food"][k]:
			shares[gi(g)] = float(pd["livelihood_food"][k][g])
		livelihood_food[k] = shares
	for k in pd.get("livelihood_goods", {}):
		if k.begins_with("_"):
			continue
		var per := {}
		for g in pd["livelihood_goods"][k]:
			per[gi(g)] = float(pd["livelihood_goods"][k][g])
		livelihood_goods[k] = per
	for k in pd["food_status"]:
		if not k.begins_with("_"):
			food_status[k] = float(pd["food_status"][k])

	var cd: Dictionary = _json(DIR + "cultures.json")
	exotic_luxury = float(cd["exotic_luxury"])
	town_extra = float(cd["town_extra"])
	for c in cd["cultures"]:
		var food := zeros()
		var needs := zeros()
		for g in cd["common_needs"]:
			needs[gi(g)] = float(cd["common_needs"][g])
		for g in cd["cultures"][c]["food"]:
			food[gi(g)] = float(cd["cultures"][c]["food"][g])
		for g in cd["cultures"][c]["needs"]:
			needs[gi(g)] = float(cd["cultures"][c]["needs"][g])
		cultures[c] = {"food": food, "needs": needs}


static func _json(path: String) -> Variant:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Could not read " + path)
		return {}
	return JSON.parse_string(text)

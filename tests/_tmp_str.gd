extends SceneTree
func _init():
	var u := UnitDB.load_default() if UnitDB.has_method("load_default") else null
	quit()

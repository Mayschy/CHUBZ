extends SceneTree
## Run against the embedded Windows pack. Source .tres tests missed the
## null cargo model serialized into v0.0.18.

func _initialize() -> void:
	var catalog: Dictionary = root.get_node("Workshop").CATALOG
	var failed := not catalog.has("cargo")
	for id in catalog:
		var model: PackedScene = catalog[id].model
		if not model or not model.can_instantiate():
			push_error("Missing exported model for %s" % id)
			failed = true
	if not failed:
		print("CHUBZ exported models PASS: ", catalog.size())
	quit(1 if failed else 0)

extends SceneTree
## Run against the embedded Windows pack. Source .tres tests missed the
## null cargo model serialized into v0.0.18.

func _initialize() -> void:
	var catalog: Dictionary = root.get_node("Workshop").CATALOG
	var failed := not catalog.has("cargo")
	for path in ["res://data/kryos_express.json","res://data/polar.json","res://data/hopper_xl.json","res://assets/models/lounge_interior.glb"]:
		if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
			push_error("Missing export: "+path)
			failed = true
	for id in catalog:
		var model: PackedScene = catalog[id].model
		if not model or not model.can_instantiate():
			push_error("Missing exported model for %s" % id)
			failed = true
	if not failed:
		print("CHUBZ exported models PASS: ", catalog.size())
	quit(1 if failed else 0)

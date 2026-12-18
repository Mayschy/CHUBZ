class_name CargoPart
extends RocketPart
## G-01 Cargo Bay. The model is assets/models/cargo_bay.glb (cargo-art); until
## that file exists a procedural bay with the same node names stands in, so the
## data file never points at a missing resource.


func _init() -> void:
	if ResourceLoader.exists(Cargo.BAY_MODEL):
		var scene = load(Cargo.BAY_MODEL)
		if scene is PackedScene:
			model = scene
			return
	model = Cargo.bay_scene()

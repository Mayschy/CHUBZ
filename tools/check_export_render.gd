extends SceneTree
## Render smoke of an exported pack under lavapipe (tools/export_check.sh with
## CHUBZ_RENDER=1). Boot reel -> menu -> hangar reel -> hall with an open G-01
## bay holding crates (beam shader, motes) -> launch reel -> pad -> ignition.
## Every .gdshader of the pack is also drawn once. Shader compile errors and
## script errors land in the log, which the shell script checks.

var nav: Node


func _initialize() -> void:
	run.call_deferred()


func frames(count: int) -> void:
	for i in count:
		await process_frame


func settle(path: String) -> bool:
	for i in 3000:
		if current_scene and current_scene.scene_file_path == path and nav.loader.phase == "":
			return true
		await process_frame
	return false


func run() -> void:
	nav = root.get_node("Navigation")
	var ok := true
	change_scene_to_file("res://scenes/boot.tscn")
	await scene_changed
	ok = await settle(nav.MENU) and ok
	print("menu ", ok, " ", Time.get_ticks_msec())
	root.get_node("Workshop").example()
	var rows: Array = root.get_node("Workshop").layout
	await frames(2)
	nav.go(nav.HALL)
	ok = await settle(nav.HALL) and ok
	print("hall ", ok, " ", Time.get_ticks_msec())
	var hall := current_scene
	hall.tests = true
	await frames(10)
	# Open the pallet bays and fill one: doors, beam, crates in the beam.
	for bay in get_nodes_in_group("cargo_bay"):
		Cargo.set_slot(bay.row, 0, "S")
		Cargo.set_slot(bay.row, 1, "L")
		hall.cargo.door_open[bay.uid()] = true
	var camera := Camera3D.new()
	hall.add_child(camera)
	camera.look_at_from_position(Vector3(23.7, 3.5, 31.0), Vector3(23.7, 1.5, 24.0))
	camera.current = true
	await frames(40)
	# Every shader of the pack, once, in front of the camera.
	var spot := camera.global_position - camera.global_basis.z * 3.0
	var shaders := []
	for dir in ["res://scripts", "res://scripts/cargo", "res://scripts/flight", "res://scripts/fx", "res://scripts/map"]:
		for file in ResourceLoader.list_directory(dir):
			if file.ends_with(".gdshader"):
				shaders.append(dir.path_join(file))
	var layer := CanvasLayer.new()
	hall.add_child(layer)
	for path in shaders:
		var shader: Shader = load(path)
		var material := ShaderMaterial.new()
		material.shader = shader
		match shader.get_mode():
			Shader.MODE_SPATIAL:
				var quad := MeshInstance3D.new()
				quad.mesh = QuadMesh.new()
				quad.material_override = material
				hall.add_child(quad)
				quad.global_position = spot
			Shader.MODE_CANVAS_ITEM:
				var rect := ColorRect.new()
				rect.size = Vector2(64, 64)
				rect.material = material
				layer.add_child(rect)
			Shader.MODE_SKY:
				var env := Environment.new()
				env.background_mode = Environment.BG_SKY
				env.sky = Sky.new()
				env.sky.sky_material = material
				camera.environment = env
	print("shaders ", shaders.size(), " ", Time.get_ticks_msec())
	await frames(6)
	camera.environment = null
	nav.go(nav.PAD)
	ok = await settle(nav.PAD) and ok
	print("pad ", ok, " ", Time.get_ticks_msec())
	await frames(3)
	current_scene._ignite()
	await frames(4)
	print("ms ", Time.get_ticks_msec())
	print("CHUBZ RENDER ", "PASS" if ok and rows.size() > 0 else "FAIL")
	quit(0 if ok else 1)

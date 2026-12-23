extends SceneTree
## Render workshop models once to a transparent atlas. Run with the Vulkan renderer.
func _initialize():
	build.call_deferred()

func build():
	var showcase := "--showcase" in OS.get_cmdline_user_args()
	var viewport := SubViewport.new()
	var rows := ceili(root.get_node("Workshop").SHOP_ORDER.size()/6.)
	viewport.size = Vector2i(1920,200*rows)
	viewport.transparent_bg = not showcase
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_4X
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.*rows
	camera.position.z = 8.0
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color("#0c202b")
	camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	camera.environment.ambient_light_color = Color("#dce8f8")
	camera.environment.ambient_light_energy = .52
	viewport.add_child(camera)
	for setting in [[-34,32,1.05,"fff4e1"],[-12,-53,.51,"95d3ff"],[-40,158,1.9,"7eeeff"]]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(setting[0],setting[1],0)
		light.light_energy = setting[2]
		light.light_color = Color(setting[3])
		viewport.add_child(light)
	var workshop = root.get_node("Workshop")
	var ids: Array = workshop.SHOP_ORDER
	if showcase:
		ids = ["collar","lounge","quad","taper","titan","titan_ring"]
		viewport.size = Vector2i(1920,1280)
		camera.size = 12.0
	for i in ids.size():
		var model: Node3D = workshop.CATALOG[ids[i]].model.instantiate()
		viewport.add_child(model)
		model.rotation_degrees = Vector3(26,-34,-10)
		if ids[i] in ["aurora","shield","titan_shield"]: model.rotation_degrees = Vector3(-42,-34,-10)
		if showcase:
			model.rotation_degrees = Vector3(-32 if ids[i]=="quad" else 19,-53 if ids[i]=="lounge" else -22,-9)
		var bounds := AABB()
		for mesh in model.find_children("*","MeshInstance3D",true,false):
			var aabb: AABB = mesh.global_transform*mesh.get_aabb()
			bounds = bounds.merge(aabb) if bounds.has_volume() else aabb
		var scale_factor := minf(2.84/bounds.size.x,1.88/bounds.size.y)
		if showcase:
			scale_factor = minf(5.1/bounds.size.x,4.35/bounds.size.y)
		model.scale *= scale_factor
		model.position = Vector3((i%6-2.5)*3.2,((rows-1)*.5-floori(i/6.))*2.,0)-bounds.get_center()*scale_factor
		if showcase:
			model.position = Vector3((i%3-1)*6.0,3.44-floori(i/3.)*6.,0)-bounds.get_center()*scale_factor
			var label := Label.new()
			label.text = workshop.CATALOG[ids[i]].title
			label.position = Vector2(i%3*640,513+floori(i/3.)*640)
			label.size = Vector2(640,65)
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.add_theme_font_size_override("font_size",34)
			label.modulate = Color("#ffb75a")
			viewport.add_child(label)
	for i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	var path := "res://docs/renders/v023/parts.png" if showcase else "res://assets/order_sheet.png"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var error := viewport.get_texture().get_image().save_png(path)
	print("shot sheet")
	quit(error)

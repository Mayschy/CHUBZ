extends SceneTree
## Render workshop models once to a transparent atlas. Run with the Vulkan renderer.
func _initialize():
	build.call_deferred()

func build():
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920,800)
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_4X
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 8.0
	camera.position.z = 8.0
	camera.environment = Environment.new()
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
	# Same order as HallOrders.sheet_order() (hall_orders.gd does not parse in --script mode).
	var ids: Array = workshop.CATALOG.keys()
	ids.erase("cargo")
	ids.sort()
	ids.append("cargo")
	for i in ids.size():
		var model: Node3D = workshop.CATALOG[ids[i]].model.instantiate()
		viewport.add_child(model)
		model.rotation_degrees = Vector3(26,-34,-10)
		var bounds := AABB()
		for mesh in model.find_children("*","MeshInstance3D",true,false):
			var aabb: AABB = mesh.global_transform*mesh.get_aabb()
			bounds = bounds.merge(aabb) if bounds.has_volume() else aabb
		var scale_factor := minf(2.84/bounds.size.x,1.88/bounds.size.y)
		model.scale *= scale_factor
		model.position = Vector3((i%6-2.5)*3.2,(1.5-floori(i/6.))*2.,0)-bounds.get_center()*scale_factor
	for i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	var error := viewport.get_texture().get_image().save_png("res://assets/order_sheet.png")
	quit(error)
